import DontBurnCore
import SwiftUI

// What the plan puts on Today's timeline: planned blocks and breaks, and
// free time, which takes a click or a drag.

/// A planned block or break on the timeline. A block shows its workspace's
/// color, its name, its project or issue, "planned" or "missed", its length,
/// its note, and the line that says it lies outside its workspace's hours.
/// A break is drawn the same way in the muted break color, with the cup and
/// its name, which is its note, reads
/// "taken" once started, filled then with the muted tint as done work is, and
/// is never missed. Drag it to move it, drag its bottom edge to
/// change its length, each by ``DayPlanner/step``; a click opens its form. The timeline's keys change
/// it once chosen, see ``TodayPlan``. VoiceOver offers the same as actions. A block that is not
/// missed offers "Insert here…" in its right-click menu, at the time clicked, and VoiceOver's
/// "Insert…", at its start, each opening the form of a new item inside it.
struct PlannedItemView: View {
    let item: PlannedItem
    let plan: TimelinePlan
    let isMissed: Bool
    /// Whether it takes a new item inside it, see ``PlanChoice/takesInsert(_:now:)``.
    let takesInsert: Bool
    let height: CGFloat
    /// The time at its top, where it is drawn from.
    let top: Date

    @GestureState private var moving: CGFloat = 0
    @GestureState private var resizing: CGFloat = 0
    /// Where the pointer last was over it, from its top, which a right-click's "Insert here…" takes.
    @State private var pointer: CGFloat?

    var body: some View {
        let perMinute = TodayTimeline.hourHeight / 60
        let isDragged = moving != 0 || resizing != 0
        let drawnHeight = max(height + CGFloat(Self.minutes(resizing)) * perMinute, 3)
        label
            .frame(height: drawnHeight, alignment: .top)
            .overlay {
                FocusOutline(isFocused: plan.isChosen(TimelinePlan.choiceItem(of: item)), height: drawnHeight)
            }
            // Lifted while it is dragged, so it reads as held above the day.
            .shadow(color: .black.opacity(isDragged ? 0.18 : 0), radius: 8, y: 3)
            .overlay(alignment: .bottom) {
                // The bottom edge, which changes the length.
                Color.clear
                    .frame(height: 6)
                    .contentShape(Rectangle())
                    .pointerStyle(.frameResize(position: .bottom))
                    .gesture(DragGesture(minimumDistance: 2).updating($resizing) { value, state, _ in
                        state = value.translation.height
                    }.onEnded { value in
                        change(plan.resize, by: Self.minutes(value.translation.height))
                    })
            }
            .offset(y: CGFloat(Self.minutes(moving)) * perMinute)
            .gesture(DragGesture(minimumDistance: 3).updating($moving) { value, state, _ in
                state = value.translation.height
            }.onEnded { value in
                change(plan.move, by: Self.minutes(value.translation.height))
            })
            .onTapGesture { plan.open(item) }
            .onContinuousHover { phase in
                if case let .active(location) = phase {
                    pointer = location.y
                }
            }
            .modifier(InsertMenu(block: insertable) { plan.insert($0, pointer.map(time(at:))) })
            .help(help)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            // So VoiceOver says what the arrow keys chose.
            .accessibilityAddTraits(plan.choice.item == TimelinePlan.choiceItem(of: item) ? .isSelected : [])
            .accessibilityLabel(spokenLabel)
            .accessibilityAction { plan.open(item) }
            .accessibilityAction(named: Text("Move earlier")) { plan.move(item, -DayPlanner.step) }
            .accessibilityAction(named: Text("Move later")) { plan.move(item, DayPlanner.step) }
            .accessibilityAction(named: Text("Shorter")) { plan.resize(item, -DayPlanner.step) }
            .accessibilityAction(named: Text("Longer")) { plan.resize(item, DayPlanner.step) }
            .accessibilityAction(named: Text("Remove")) { plan.remove(item) }
            .accessibilityActions {
                if let block = insertable {
                    Button("Insert…") { plan.insert(block, nil) }
                }
            }
    }

    /// The block, when it takes a new item inside it: not a break, and not missed.
    private var insertable: TimeBlock? {
        guard takesInsert, case let .block(block) = item else { return nil }
        return block
    }

    /// The time at `offset` points below its top, which lies 1 pt below where it is drawn from,
    /// as on a free stretch.
    private func time(at offset: CGFloat) -> Date {
        top.addingTimeInterval(TimeInterval((offset + 1) / TodayTimeline.hourHeight * 3600))
    }

    /// The prototype's `b plan`: the surface with a hairline, the bar in the
    /// workspace's color or the muted break color, and one line with the
    /// name, the project or issue, then the state and the length. Under it,
    /// as far as they fit, a block's own note, then its note when it lies
    /// outside the working hours. Where only one line fits, its own note
    /// follows the project or issue on it, and in the compact line it shows
    /// only on hover. Untinted, unlike done work, and the words say so too. A
    /// taken break is tinted instead, as done work is. A break's note is its
    /// name, so it has no line of its own.
    private var label: some View {
        let isShort = height < 32
        let length = blockLength(item.plannedMinutes)
        let lines = notesBelow
        // On the one line only where no line under it shows it, and never in the compact line.
        let inlineNote = lines.isEmpty && height >= 14 ? note : nil
        // The surface alone sets the size: a 15-minute item's line is taller
        // than the item, and the item must end where its time does. The
        // hairline goes under the line, which a 15-minute item's letters reach.
        return Color.surface
            .overlay {
                // A taken break is filled as done work is, the prototype's `b`, so it reads as done.
                if isTaken {
                    Color.muted.opacity(0.14)
                } else {
                    RoundedRectangle(cornerRadius: min(8, height / 2)).strokeBorder(Color.line)
                }
            }
            .overlay(alignment: isShort ? .leading : .topLeading) {
                if height >= 8 {
                    VStack(alignment: .leading, spacing: 2) {
                        // In a narrow lane the detail goes first, then the length. The state
                        // stays whole, and the name is cut only when nothing else is left.
                        ViewThatFits(in: .horizontal) {
                            line(state: stateWord(length: length), note: inlineNote)
                            line(state: stateWord(length: nil), note: inlineNote)
                            HStack(spacing: 8) {
                                name
                                state.fixedSize()
                            }
                        }
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line)
                                .foregroundStyle(Color.muted)
                        }
                    }
                    .planLine(height: height)
                    .lineLimit(1)
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .padding(.top, isShort ? 0 : 8)
                }
            }
            .overlay(alignment: .leading) { color.frame(width: 4) }
            .clipShape(.rect(cornerRadius: min(8, height / 2)))
    }

    /// The name and the state whole, with the detail between them taking
    /// what room is left, cut, so it never decides whether the line fits.
    /// `note` follows the detail after a dot, and is cut first.
    private func line(state: Text, note: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            name.fixedSize()
            (withNote(detail.map { Text(verbatim: $0) }, note) ?? Text(verbatim: ""))
                .foregroundStyle(Color.muted)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            state
                .foregroundStyle(Color.muted)
                .fixedSize()
        }
    }

    /// The workspace's name, or the cup and the break's name.
    private var name: some View {
        HStack(spacing: 4) {
            if case .plannedBreak = item {
                Image(systemName: "cup.and.heat.waves")
                    .accessibilityHidden(true)
            }
            Text(verbatim: shownName)
                .fontWeight(.semibold)
        }
        .foregroundStyle(isMissed || item.isBreak ? Color.muted : Color.ink)
    }

    private var state: some View {
        stateWord(length: nil)
            .foregroundStyle(Color.muted)
    }

    /// "missed" for a missed block, "taken" for a break that was started,
    /// otherwise "planned", with `length` after it when given.
    private func stateWord(length: String?) -> Text {
        switch (isMissed, isTaken, length) {
        case let (true, _, length?): Text("missed, \(length)")
        case (true, _, nil): Text("missed")
        case let (false, true, length?): Text("taken, \(length)")
        case (false, true, nil): Text("taken")
        case let (false, false, length?): Text("planned, \(length)")
        case (false, false, nil): Text("planned")
        }
    }

    /// Whether it is a break that was started.
    private var isTaken: Bool {
        if case let .plannedBreak(plannedBreak) = item {
            return plannedBreak.isStarted
        }
        return false
    }

    private var color: Color {
        switch item {
        case let .block(block): isMissed ? Color.muted : block.workspace?.color.color ?? Color.muted
        case .plannedBreak: Color.muted
        }
    }

    private var shownName: String {
        switch item {
        case let .block(block): block.workspace?.name.shownName ?? ""
        case let .plannedBreak(plannedBreak): plannedBreak.breakName
        }
    }

    private var detail: String? {
        guard case let .block(block) = item else { return nil }
        return plannedDetail(of: block)
    }

    /// A block's own note as one line, or `nil` for none and for a break, whose note is its name.
    private var note: String? {
        guard case let .block(block) = item else { return nil }
        return block.note.shownNote
    }

    /// A block's note when it lies outside the working hours, or `nil`.
    private var outsideNote: String? {
        guard case let .block(block) = item else { return nil }
        return plan.outsideNote(block)
    }

    /// The lines under the first, each 17 pt with its gap: the block's own
    /// note, then its note outside the working hours, as many as fit.
    private var notesBelow: [String] {
        let room = Int((height - 23) / 17)
        return Array([note, outsideNote].compactMap(\.self).prefix(max(room, 0)))
    }

    /// The block's own note and its note outside the working hours, whole, then the mouse and the
    /// keys, and, on a block that takes one, the ways to insert an item inside it.
    private var help: Text {
        let keys = insertable == nil ? Text("""
        Drag to move, drag the bottom edge to change the length. Once chosen with the arrow keys, \
        Option and an arrow key move it, Shift and an arrow key change the length, Delete removes it.
        """) : Text("""
        Drag to move, drag the bottom edge to change the length, right-click to insert here. Once chosen \
        with the arrow keys, Option and an arrow key move it, Shift and an arrow key change the length, \
        I inserts a block or a break, Delete removes it.
        """)
        var help = keys
        if let outsideNote {
            help = Text("\(outsideNote). \(help)")
        }
        if let note {
            help = Text("\(note). \(help)")
        }
        return help
    }

    private var spokenLabel: Text {
        let interval = item.plannedInterval
        switch item {
        case let .block(block):
            let label = plannedSpokenLabel(block, from: interval.start, to: interval.end, isMissed: isMissed)
            guard let outsideNote else { return label }
            return Text("\(label), \(outsideNote)")
        case let .plannedBreak(plannedBreak):
            let from = timeOfDay(interval.start), until = timeOfDay(interval.end)
            return plannedBreak.isStarted
                ? Text("\(plannedBreak.breakName) from \(from) to \(until), taken break")
                : Text("\(plannedBreak.breakName) from \(from) to \(until), planned break")
        }
    }

    /// The whole steps a drag of `distance` points covers, in minutes.
    private static func minutes(_ distance: CGFloat) -> Int {
        DayPlanner.snapped(Double(distance / TodayTimeline.hourHeight * 60))
    }

    /// Takes `action` by `minutes`, unless the drag ended where it began.
    private func change(_ action: (PlannedItem, Int) -> Void, by minutes: Int) {
        if minutes != 0 {
            action(item, minutes)
        }
    }
}

/// A planned block's issue key and title, or its project's name, or `nil` for neither.
func plannedDetail(of block: TimeBlock) -> String? {
    if let issue = block.issueLink?.issue {
        return issue.title.isEmpty ? issue.key : "\(issue.key) \(issue.title)"
    }
    return block.project?.name.shownName
}

/// What VoiceOver reads of a block planned from `start` to `end`, such as
/// "Acme from 11:30 to 13:00, Web shop, planned", or "missed", with the
/// block's whole note at the end.
func plannedSpokenLabel(_ block: TimeBlock, from start: Date, to end: Date, isMissed: Bool) -> Text {
    let name = block.workspace?.name.shownName ?? ""
    let from = timeOfDay(start), until = timeOfDay(end)
    let state = isMissed ? Text("missed") : Text("planned")
    let label = plannedDetail(of: block).map { Text("\(name) from \(from) to \(until), \($0), \(state)") }
        ?? Text("\(name) from \(from) to \(until), \(state)")
    return block.note.shownNote.map { Text("\(label), \($0)") } ?? label
}

extension TodayTimeline {
    /// The plan's blocks, breaks and openings, each in its place among the
    /// timeline's items. `places` holds the blocks' places, then the breaks',
    /// then the openings', and `widths` the width each takes, in that order.
    @ViewBuilder
    func planLayer(_ plan: TimelinePlan, places: ArraySlice<Place>, widths: ArraySlice<CGFloat>) -> some View {
        let first = places.startIndex
        let items = plan.blocks.map(PlannedItem.block) + plan.breaks.map(PlannedItem.plannedBreak)
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            let place = places[first + index]
            let span = plan.span(of: item, in: timeline.bounds)
            let slot = slot(from: span.start, to: span.end, in: place, width: widths[first + index])
            PlannedItemView(
                item: item, plan: plan, isMissed: item.isMissed(at: now),
                takesInsert: PlanChoice.takesInsert(item, now: now), height: slot.height, top: span.start,
            )
            .frame(width: slot.width, height: slot.height, alignment: .top)
            .offset(x: slot.minX, y: slot.minY)
            .accessibilitySortPriority(place.priority)
        }
        ForEach(Array(plan.openings.enumerated()), id: \.element.id) { index, opening in
            let ordinal = first + items.count + index, place = places[ordinal]
            let slot = slot(from: opening.interval.start, to: opening.interval.end, in: place, width: widths[ordinal])
            OpeningItem(opening: opening, height: slot.height, plan: plan)
                .frame(width: slot.width, height: slot.height)
                .offset(x: slot.minX, y: slot.minY)
                .accessibilitySortPriority(place.priority)
        }
    }

    /// A span's lane, how many lanes its group has, and its priority for
    /// VoiceOver, which reads the spans in time order.
    struct Place {
        let lane: Int
        let lanes: Int
        let priority: Double
    }

    /// The ``Place`` of each of `spans`, in any order, after ``places(of:)``.
    /// Spans that start together keep their order.
    static func places(ofUnsorted spans: [(start: Date, end: Date)]) -> [Place] {
        let order = spans.indices.sorted { (spans[$0].start, $0) < (spans[$1].start, $1) }
        var result = Array(repeating: Place(lane: 0, lanes: 1, priority: 0), count: spans.count)
        for (rank, (index, place)) in zip(order, places(of: order.map { spans[$0] })).enumerated() {
            result[index] = Place(lane: place.lane, lanes: place.lanes, priority: Double(spans.count - rank))
        }
        return result
    }

    /// The lane of each of `items`, the spans as drawn in the order of their
    /// starts, and how many lanes its group has. A group is a run of items
    /// that overlap one another, directly or through others. Each item takes
    /// the first lane free at its start.
    private static func places(of items: [(start: Date, end: Date)]) -> [(lane: Int, lanes: Int)] {
        var places: [(lane: Int, lanes: Int)] = []
        var ends: [Date] = []
        var groupStart = 0
        var groupEnd = Date.distantPast
        func closeGroup(before index: Int) {
            for member in groupStart ..< index {
                places[member].lanes = ends.count
            }
            ends = []
            groupStart = index
        }
        for (index, item) in items.enumerated() {
            if item.start >= groupEnd {
                closeGroup(before: index)
            }
            if let free = ends.firstIndex(where: { $0 <= item.start }) {
                places.append((free, 1))
                ends[free] = item.end
            } else {
                places.append((ends.count, 1))
                ends.append(item.end)
            }
            groupEnd = max(groupEnd, item.end)
        }
        closeGroup(before: items.count)
        return places
    }
}
