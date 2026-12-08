import DontBurnCore
import SwiftUI

// What the plan puts on Today's timeline, planned blocks and free gaps,
// and the summary beside it.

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

    var body: some View {
        let perMinute = TodayTimeline.hourHeight / 60
        let color = isMissed ? Color.muted : block.workspace?.color.color ?? Color.muted
        label(color: color)
            .frame(height: max(height + CGFloat(Self.minutes(resizing)) * perMinute, 3), alignment: .top)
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

    /// One line: the name, the project or issue, the state and the length.
    private func label(color: Color) -> some View {
        ZStack(alignment: height < 32 ? .leading : .topLeading) {
            Color.surface
            color.opacity(0.08)
            if height >= 14 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: block.workspace?.name.shownName ?? "")
                        .fontWeight(.semibold)
                        .layoutPriority(2)
                    if let detail {
                        Text(verbatim: detail)
                            .foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                    (isMissed ? Text("missed") : Text("planned"))
                        .foregroundStyle(Color.muted)
                        .layoutPriority(1)
                    Text(verbatim: MenuBarLabel.hoursAndMinutes(TimeInterval(block.plannedMinutes * 60)))
                        .monospacedDigit()
                        .layoutPriority(1)
                }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, height < 32 ? 0 : 8)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: min(8, height / 2))
                .strokeBorder(color.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .overlay(alignment: .leading) { color.frame(width: 4) }
        .clipShape(.rect(cornerRadius: min(8, height / 2)))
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
        case .delete, .deleteForward: plan.remove(block)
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

    var body: some View {
        let free = Duration.seconds(Int(opening.interval.duration) / 60 * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        let text = Text("\(free) free, click to add a block")
        RoundedRectangle(cornerRadius: min(8, height / 2))
            .strokeBorder(Color.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .overlay(alignment: .leading) {
                if height >= 14 {
                    text
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                        .padding(.leading, 14)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { isAsking = true }
            .focusable()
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

/// The popover of a free gap: one row per workspace that is not off then,
/// with the block a click adds. The arrow keys choose a row and Return adds it.
private struct OfferList: View {
    let offers: [PlanningDay.BlockOffer]
    let add: (PlanningDay.BlockOffer) -> Void

    @State private var chosen = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if offers.isEmpty {
                Text("Every workspace is off then.")
                    .foregroundStyle(Color.muted)
                    .padding(8)
            }
            ForEach(Array(offers.enumerated()), id: \.element.id) { index, offer in
                let end = offer.start.addingTimeInterval(TimeInterval(offer.minutes * 60))
                Button {
                    add(offer)
                } label: {
                    HStack(spacing: 12) {
                        WorkspaceName(workspace: offer.workspace)
                        Spacer(minLength: 0)
                        Text(verbatim: timeRange(offer.start, end))
                            .monospacedDigit()
                            .foregroundStyle(Color.muted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(index == chosen ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add \(offer.workspace.name.shownName) block, \(timeRange(offer.start, end))"))
            }
        }
        .padding(6)
        .frame(minWidth: 240)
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

/// The summary beside the timeline, after the prototype's `m-rail`:
/// "Planned 6:00 of 8:00" over its bar, or "Day off" on a day off, then the
/// done and planned time of each workspace and of the meetings, and the time
/// of the day with no plan yet. Meetings show only while some count.
struct PlanSummaryRail: View {
    let summary: DayPlan.Summary
    let isDayOff: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isDayOff {
                Text("Day off")
                    .fontWeight(.semibold)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Planned \(Self.clock(summary.planned)) of \(Self.clock(summary.target))")
                        .fontWeight(.semibold)
                    ProgressView(value: min(summary.planned, summary.target), total: max(summary.target, 1))
                        .accessibilityHidden(true)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    Text("done")
                        .gridColumnAlignment(.trailing)
                    Text("plan")
                        .gridColumnAlignment(.trailing)
                }
                .foregroundStyle(Color.muted)
                .accessibilityHidden(true)
                ForEach(summary.workspaces) { time in
                    row(time.workspace.name.shownName, done: time.done, planned: time.planned) {
                        WorkspaceName(workspace: time.workspace)
                    }
                }
                if summary.meetings > 0 {
                    row(String(localized: "Meetings"), done: nil, planned: summary.meetings) {
                        HStack(spacing: 6) {
                            Circle().fill(Color.muted).frame(width: 8, height: 8)
                            Text("Meetings")
                        }
                    }
                }
            }
            .monospacedDigit()
            unplanned
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12.5))
        .padding(20)
    }

    /// One row: what it is, its done time or a dash, and its planned time.
    private func row(
        _ name: String, done: TimeInterval?, planned: TimeInterval, @ViewBuilder label: () -> some View,
    ) -> some View {
        GridRow {
            label()
            Text(verbatim: done.map(Self.clock) ?? "–")
            Text(verbatim: Self.clock(planned))
                .fontWeight(.semibold)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(done.map { Text("\(name), done \(spokenTime($0)), planned \(spokenTime(planned))") }
            ?? Text("\(name), planned \(spokenTime(planned))"))
    }

    /// "No plan yet for 2 hours of the day.", from now to the working day's end.
    private var unplanned: Text {
        guard summary.unplanned >= 60 else { return Text("Nothing is left without a plan.") }
        let time = Duration.seconds(Int(summary.unplanned) / 60 * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return Text("No plan yet for \(time) of the day.")
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        MenuBarLabel.hoursAndMinutes(seconds)
    }
}
