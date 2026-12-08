import DontBurnCore
import SwiftUI

// What the plan puts on Today's timeline, planned blocks and free gaps.

/// A planned block on the timeline: its workspace's color, its name, its
/// project or issue, "planned" or "missed", and its length. The words, not
/// the color, tell it from a done one. Drag it to move it, drag its bottom
/// edge to change its length, each by ``DayPlanner/step``; a click or Return
/// opens its form. The arrow keys move it, with Shift they change its
/// length, and Delete removes it. VoiceOver offers the same as actions.
struct PlannedBlockItem: View {
    let block: TimeBlock
    let plan: TimelinePlan
    let isMissed: Bool
    let height: CGFloat

    @GestureState private var moving: CGFloat = 0
    @GestureState private var resizing: CGFloat = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        let perMinute = TodayTimeline.hourHeight / 60
        let color = isMissed ? Color.muted : block.workspace?.color.color ?? Color.muted
        let isDragged = moving != 0 || resizing != 0
        let drawnHeight = max(height + CGFloat(Self.minutes(resizing)) * perMinute, 3)
        label(color: color)
            .frame(height: drawnHeight, alignment: .top)
            .overlay {
                FocusOutline(isFocused: isFocused, height: drawnHeight)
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
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(phases: .down, action: press)
            .help(Text("""
            Drag to move, drag the bottom edge to change the length. Arrow keys move it, with Shift they \
            change the length, Delete removes it.
            """))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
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
        return ZStack(alignment: isShort ? .leading : .topLeading) {
            Color.surface
            if height >= 14 {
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
                .font(.system(size: 12.5))
                .lineLimit(1)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, isShort ? 0 : 8)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: min(8, height / 2)).strokeBorder(Color.line)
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

    /// The issue's key and title, or the project's name, or `nil` for neither.
    private var detail: String? {
        if let issue = block.issueLink?.issue {
            return issue.title.isEmpty ? issue.key : "\(issue.key) \(issue.title)"
        }
        return block.project?.name.shownName
    }

    private var spokenLabel: Text {
        let name = block.workspace?.name.shownName ?? ""
        let end = block.plannedStart.addingTimeInterval(TimeInterval(block.plannedMinutes * 60))
        let from = timeOfDay(block.plannedStart), until = timeOfDay(end)
        let state = isMissed ? Text("missed") : Text("planned")
        guard let detail else { return Text("\(name) from \(from) to \(until), \(state)") }
        return Text("\(name) from \(from) to \(until), \(detail), \(state)")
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

    private func press(_ key: KeyPress) -> KeyPress.Result {
        let step = DayPlanner.step
        let changesLength = key.modifiers.contains(.shift)
        switch key.key {
        case .upArrow, .downArrow:
            let minutes = key.key == .upArrow ? -step : step
            (changesLength ? plan.resize : plan.move)(block, minutes)
        case .delete, .deleteForward:
            // Let go of the focus first, so it never passes to the next block for another Delete.
            isFocused = false
            plan.remove(block)
        case .return, .space: plan.open(block)
        default: return .ignored
        }
        return .handled
    }
}

/// A free gap of the working day: "30 min free, click to add a block". A
/// click, Return or Space asks which workspace in a popover. VoiceOver adds a
/// block of each workspace straight from its actions.
struct OpeningItem: View {
    let opening: PlanningDay.Opening
    let height: CGFloat
    let add: (PlanningDay.BlockOffer) -> Void

    @State private var isAsking = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let free = Duration.seconds(Int(opening.interval.duration) / 60 * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        let text = Text("\(free) free, click to add a block")
        // The prototype's `b add`: a dashed outline in the muted ink, its words in the middle.
        RoundedRectangle(cornerRadius: min(8, height / 2))
            .strokeBorder(Color.muted, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .overlay {
                if height >= 14 {
                    text
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                }
            }
            .overlay {
                FocusOutline(isFocused: isFocused, height: height)
            }
            .contentShape(Rectangle())
            .onTapGesture { isAsking = true }
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.return, .space]) { _ in
                isAsking = true
                return .handled
            }
            .popover(isPresented: $isAsking) {
                OfferList(offers: opening.offers) { offer in
                    isAsking = false
                    add(offer)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(text)
            .accessibilityAction { isAsking = true }
            .accessibilityActions {
                ForEach(opening.offers) { offer in
                    Button("Add \(offer.workspace.name.shownName) block") { add(offer) }
                }
            }
    }
}

/// The popover of a free gap, after the compact panel's quick start rows:
/// one row per workspace that is not off then, with its dot, its name and
/// the block's length, and the times the block takes. The arrow keys choose
/// a row, outlined with ↵ as the panel's default row, and Return adds it.
private struct OfferList: View {
    let offers: [PlanningDay.BlockOffer]
    let add: (PlanningDay.BlockOffer) -> Void

    @State private var chosen = 0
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
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(.upArrow) {
            chosen = max(chosen - 1, 0)
            return .handled
        }
        .onKeyPress(.downArrow) {
            chosen = min(chosen + 1, max(offers.count - 1, 0))
            return .handled
        }
        .onKeyPress(.return) {
            if offers.indices.contains(chosen) {
                add(offers[chosen])
            }
            return .handled
        }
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
