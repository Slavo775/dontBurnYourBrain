import DontBurnCore
import SwiftUI

// What the plan puts on Today's timeline, planned blocks and free gaps.

/// A planned block on the timeline: its workspace's color, its name, its
/// project or issue, "planned" or "missed", and its length. The words, not
/// the color, tell it from a done one. Drag it to move it, drag its bottom
/// edge to change its length, each by ``DayPlanner/step``; a click opens its
/// form. The timeline's keys change it once chosen, see ``TodayPlan``.
/// VoiceOver offers the same as actions.
struct PlannedBlockItem: View {
    let block: TimeBlock
    let plan: TimelinePlan
    let isMissed: Bool
    let height: CGFloat

    @GestureState private var moving: CGFloat = 0
    @GestureState private var resizing: CGFloat = 0

    var body: some View {
        let perMinute = TodayTimeline.hourHeight / 60
        let color = isMissed ? Color.muted : block.workspace?.color.color ?? Color.muted
        let isDragged = moving != 0 || resizing != 0
        let drawnHeight = max(height + CGFloat(Self.minutes(resizing)) * perMinute, 3)
        label(color: color)
            .frame(height: drawnHeight, alignment: .top)
            .overlay {
                FocusOutline(isFocused: plan.isChosen(.block(block.id)), height: drawnHeight)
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
            .onTapGesture { plan.open(block) }
            .help(Text("""
            Drag to move, drag the bottom edge to change the length. Once chosen with the arrow keys, \
            Option and an arrow key move it, Shift and an arrow key change the length, Delete removes it.
            """))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            // So VoiceOver says what the arrow keys chose.
            .accessibilityAddTraits(plan.choice.item == .block(block.id) ? .isSelected : [])
            .accessibilityLabel(spokenLabel)
            .accessibilityAction { plan.open(block) }
            .accessibilityAction(named: Text("Move earlier")) { plan.move(block, -DayPlanner.step) }
            .accessibilityAction(named: Text("Move later")) { plan.move(block, DayPlanner.step) }
            .accessibilityAction(named: Text("Shorter")) { plan.resize(block, -DayPlanner.step) }
            .accessibilityAction(named: Text("Longer")) { plan.resize(block, DayPlanner.step) }
            .accessibilityAction(named: Text("Remove")) { plan.remove(block) }
    }

    /// The prototype's `b plan`: the surface with a hairline, the workspace's
    /// bar, and one line with the name, the project or issue, then the state
    /// and the length. Untinted, unlike done work, and the words say so too.
    private func label(color: Color) -> some View {
        let isShort = height < 32
        let length = blockLength(block.plannedMinutes)
        // The surface alone sets the size: a 15-minute block's line is taller
        // than the block, and the block must end where its time does. The
        // hairline goes under the line, which a 15-minute block's letters reach.
        return Color.surface
            .overlay { RoundedRectangle(cornerRadius: min(8, height / 2)).strokeBorder(Color.line) }
            .overlay(alignment: isShort ? .leading : .topLeading) {
                if height >= 8 {
                    // In a narrow lane the detail goes first, then the length. The state
                    // stays whole, and the name is cut only when nothing else is left.
                    ViewThatFits(in: .horizontal) {
                        line(state: isMissed ? Text("missed, \(length)") : Text("planned, \(length)"))
                        line(state: isMissed ? Text("missed") : Text("planned"))
                        HStack(spacing: 8) {
                            name
                            state.fixedSize()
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
    private func line(state: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            name.fixedSize()
            Text(verbatim: detail ?? "")
                .foregroundStyle(Color.muted)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            state
                .foregroundStyle(Color.muted)
                .fixedSize()
        }
    }

    private var name: some View {
        Text(verbatim: block.workspace?.name.shownName ?? "")
            .fontWeight(.semibold)
            .foregroundStyle(isMissed ? Color.muted : Color.ink)
    }

    private var state: some View {
        (isMissed ? Text("missed") : Text("planned"))
            .foregroundStyle(Color.muted)
    }

    private var detail: String? {
        plannedDetail(of: block)
    }

    private var spokenLabel: Text {
        let end = block.plannedStart.addingTimeInterval(TimeInterval(block.plannedMinutes * 60))
        return plannedSpokenLabel(block, from: block.plannedStart, to: end, isMissed: isMissed)
    }

    /// The whole steps a drag of `distance` points covers, in minutes.
    private static func minutes(_ distance: CGFloat) -> Int {
        DayPlanner.snapped(Double(distance / TodayTimeline.hourHeight * 60))
    }

    /// Takes `action` by `minutes`, unless the drag ended where it began.
    private func change(_ action: (TimeBlock, Int) -> Void, by minutes: Int) {
        if minutes != 0 {
            action(block, minutes)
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
/// "Acme from 11:30 to 13:00, Web shop, planned", or "missed".
func plannedSpokenLabel(_ block: TimeBlock, from start: Date, to end: Date, isMissed: Bool) -> Text {
    let name = block.workspace?.name.shownName ?? ""
    let from = timeOfDay(start), until = timeOfDay(end)
    let state = isMissed ? Text("missed") : Text("planned")
    guard let detail = plannedDetail(of: block) else { return Text("\(name) from \(from) to \(until), \(state)") }
    return Text("\(name) from \(from) to \(until), \(detail), \(state)")
}

/// A free gap of the working day: "30 min free, click to add a block". A
/// click, or Return once chosen, asks which workspace in a popover.
/// VoiceOver adds a block of each workspace straight from its actions.
struct OpeningItem: View {
    let opening: PlanningDay.Opening
    let height: CGFloat
    let plan: TimelinePlan

    var body: some View {
        let free = Duration.seconds(Int(opening.interval.duration) / 60 * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        let text = Text("\(free) free, click to add a block")
        // The prototype's `b add`: a dashed outline in the muted ink, its words in the middle.
        RoundedRectangle(cornerRadius: min(8, height / 2))
            .strokeBorder(Color.muted, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .overlay {
                if height >= 8 {
                    text
                        // The outline of a 15-minute gap, and an hour's line, break around the words.
                        .background(Color.surface.padding(.horizontal, -4))
                        .planLine(height: height)
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                }
            }
            .overlay {
                FocusOutline(isFocused: plan.isChosen(.opening(opening.id)), height: height)
            }
            .contentShape(Rectangle())
            .onTapGesture { plan.choice.ask(opening) }
            // Closing touches the popover alone, never the choice, which an add has moved on by then.
            .popover(isPresented: Binding(get: { plan.choice.asking == opening.id }, set: { asks in
                if !asks {
                    plan.choice.closeOffer(of: opening.id)
                }
            })) {
                OfferList(offers: opening.offers, chosen: plan.choice.offer, add: plan.add)
                    .onKeyPress(phases: [.down, .repeat], action: plan.press)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(plan.choice.item == .opening(opening.id) ? .isSelected : [])
            .accessibilityLabel(text)
            .accessibilityAction { plan.choice.ask(opening) }
            .accessibilityActions {
                // SwiftUI hands these actions to the accessibility API last first,
                // so the reversed list reads in the popover's order: the
                // workspaces whose hours hold the start first, then the others.
                ForEach(opening.offers.reversed()) { offer in
                    Button("Add \(offer.workspace.name.shownName) block") { plan.add(offer) }
                }
            }
    }
}

/// The popover of a free gap, after the compact panel's quick start rows:
/// one row per offer, see ``PlanningDay/Opening/offers``, with its dot, its name and
/// the block's length, and the times the block takes. The arrow keys choose
/// a row, outlined with ↵ as the panel's default row, and Return adds it:
/// the timeline's ``TodayPlan`` handles the keys, here or where they arrive.
private struct OfferList: View {
    let offers: [PlanningDay.BlockOffer]
    let chosen: Int
    let add: (PlanningDay.BlockOffer) -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add a block")
                .fontWeight(.semibold)
                .padding(.horizontal, 4)
            if offers.isEmpty {
                Text("Every workspace is off then.")
                    .foregroundStyle(Color.muted)
                    .padding(.horizontal, 4)
            }
            ForEach(Array(offers.enumerated()), id: \.element.id) { index, offer in
                let end = offer.start.addingTimeInterval(TimeInterval(offer.minutes * 60))
                Button {
                    add(offer)
                } label: {
                    StartRow(key: nil, isDefault: index == chosen) {
                        WorkspaceDot(color: offer.workspace.color)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(verbatim: offer.workspace.name.shownName)
                                    .fontWeight(.semibold)
                                    .lineLimit(1)
                                Text(blockLength(offer.minutes))
                                    .foregroundStyle(Color.muted)
                                    .fixedSize()
                            }
                            Text(verbatim: timeRange(offer.start, end))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(Color.muted)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add \(offer.workspace.name.shownName) block, \(timeRange(offer.start, end))"))
            }
        }
        .padding(12)
        .frame(width: 280)
        // Takes the keys while the popover is key, also with Keyboard navigation off.
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
    }
}

extension TodayTimeline {
    /// The plan's blocks and openings, each in its place among the timeline's
    /// items. `places` holds the blocks' places, then the openings'.
    @ViewBuilder
    func planLayer(_ plan: TimelinePlan, places: ArraySlice<Place>, width: CGFloat) -> some View {
        let first = places.startIndex
        ForEach(Array(plan.blocks.enumerated()), id: \.element.id) { index, block in
            let place = places[first + index]
            let span = plan.span(of: block, in: timeline.bounds)
            let slot = slot(from: span.start, to: span.end, in: place, width: width)
            PlannedBlockItem(block: block, plan: plan, isMissed: block.isMissed(at: now), height: slot.height)
                .frame(width: slot.width, height: slot.height, alignment: .top)
                .offset(x: slot.minX, y: slot.minY)
                .accessibilitySortPriority(place.priority)
        }
        ForEach(Array(plan.openings.enumerated()), id: \.element.id) { index, opening in
            let place = places[first + plan.blocks.count + index]
            let slot = slot(from: opening.interval.start, to: opening.interval.end, in: place, width: width)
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

private extension View {
    /// The timeline's 12.5 pt line, or a 9 pt one in a plan's item too short
    /// for it, under about 19 minutes, so a 15-minute block or gap still says
    /// what it is in its own place, and nothing moves on screen. Raised a
    /// point, so its descenders stay inside the item as its capitals do.
    func planLine(height: CGFloat) -> some View {
        let isCompact = height < 14
        return font(.system(size: isCompact ? 9 : 12.5)).offset(y: isCompact ? -1 : 0)
    }
}

/// The keyboard focus on a plan's item, drawn in the item's own shape, and
/// only in the key window, as the system draws its ring. The system's ring
/// kept an earlier size after the plan changed, so it stood taller than the
/// gap it marked.
private struct FocusOutline: View {
    let isFocused: Bool
    let height: CGFloat

    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if isFocused, activeState == .key {
            RoundedRectangle(cornerRadius: min(8, height / 2))
                .strokeBorder(Color.accentColor, lineWidth: 2)
        }
    }
}
