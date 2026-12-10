import DontBurnCore
import SwiftUI

// The day plan in the panel: the planned block or break above the quick
// start rows, and the planned rows of the expanded panel's "Today". Each
// starts its item through ``PanelNavigation/startPlanned(_:with:)``, asking
// first while a block's workspace is off. With no plan they are left out, so
// the panel looks as it does without one.

/// Above the quick start rows on "Nothing running": the planned block or
/// break that is due, or else the next of today, drawn as a quick start row,
/// with "due now" or "planned" under its name and its start time where a row
/// has its key. A break shows the cup in place of the workspace's dot. A
/// click, Return or the keypad's Enter start it. Left out while the page
/// offers none, see ``DuePlan/panelOffer(isRunning:hasWorkspaces:)``.
struct PanelPlanLine: View {
    let countdown: Countdown
    let navigation: PanelNavigation

    var body: some View {
        if let item = countdown.plan?.panelOffer(
            isRunning: countdown.panel != nil, hasWorkspaces: !countdown.workspaces.isEmpty,
        ) {
            switch item {
            case let .block(block):
                if let workspace = block.workspace {
                    blockLine(block, in: workspace)
                }
            case let .plannedBreak(plannedBreak):
                breakLine(plannedBreak)
            }
            if navigation.planStartFailed {
                (item.isBreak ? Text("This break is no longer planned.") : Text("This block is no longer planned."))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.bad)
            }
        }
    }

    private func blockLine(_ block: TimeBlock, in workspace: Workspace) -> some View {
        // Hatched while its start asks first, as the workspace's own row.
        let isOff = countdown.dayOff.off(workspace.id)?.asksBeforeStart == true
        return Button {
            navigation.startPlanned(.block(block), with: countdown)
        } label: {
            StartRow(key: nil, isDefault: true, hatching: isOff ? workspace.color : nil) {
                WorkspaceDot(color: workspace.color, isOutlined: isOff)
                rowText(
                    name: workspace.name.shownName,
                    length: countdown.plan.flatMap { shortenedLength($0.length(of: block)) }
                        ?? blockLength(block.plannedMinutes),
                    state: plannedState(block, at: countdown.now),
                )
                Spacer(minLength: 0)
                startTime(block.plannedStart)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(plannedStartLabel(block, name: workspace.name.shownName, countdown: countdown))
    }

    private func breakLine(_ plannedBreak: TimeBlock) -> some View {
        Button {
            navigation.startPlanned(.plannedBreak(plannedBreak), with: countdown)
        } label: {
            StartRow(key: nil, isDefault: true) {
                // Muted, as the panel's own break: no workspace, so no strong colour.
                Image(systemName: "cup.and.heat.waves")
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                rowText(
                    name: plannedBreak.breakName, length: blockLength(plannedBreak.plannedMinutes),
                    state: plannedState(plannedBreak, at: countdown.now),
                )
                Spacer(minLength: 0)
                startTime(plannedBreak.plannedStart)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Start \(plannedBreak.breakName), \(plannedWhen(plannedBreak, at: countdown.now))"))
    }

    /// The name and the length over the state, as a quick start row has them.
    private func rowText(name: String, length: String, state: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(name)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(length)
                    .foregroundStyle(Color.muted)
                    .fixedSize()
            }
            Text(state)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .lineLimit(1)
        }
    }

    /// Whole, so a long name or key is cut before the time.
    private func startTime(_ start: Date) -> some View {
        Text(timeOfDay(start))
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(Color.muted)
            .fixedSize()
    }
}

/// One planned row of the expanded panel's "Today", as the prototype's
/// planned `m-ev`: the start, a dashed bar in the workspace's color, or the
/// muted break color for a break, the workspace or the break's name over
/// "due now" or "planned", with a block's issue key, and the length as the
/// other rows give it. A click starts it.
struct PanelPlannedRow: View {
    let item: PlannedItem
    let countdown: Countdown
    let navigation: PanelNavigation

    var body: some View {
        Button {
            navigation.startPlanned(item, with: countdown)
        } label: {
            HStack(spacing: 10) {
                Text(timeOfDay(item.plannedStart))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .fixedSize()
                    // One column, so the bars line up.
                    .frame(minWidth: 40, alignment: .leading)
                // The prototype's `bar plan`: dashes of 4 pt, paler than a solid bar.
                Path { path in
                    path.move(to: CGPoint(x: 2, y: 0))
                    path.addLine(to: CGPoint(x: 2, y: 36))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 4, dash: [4, 4]))
                .frame(width: 4, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .fontWeight(.semibold)
                    Text(state)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(length)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .fixedSize()
            }
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // On the button itself, so it stays one element that VoiceOver can press.
        .accessibilityLabel(spokenLabel)
    }

    private var color: Color {
        switch item {
        case let .block(block): block.workspace?.color.color ?? Color.muted
        case .plannedBreak: Color.muted
        }
    }

    private var name: String {
        switch item {
        case let .block(block): block.workspace?.name.shownName ?? ""
        case let .plannedBreak(plannedBreak): plannedBreak.breakName
        }
    }

    private var state: String {
        switch item {
        case let .block(block): plannedState(block, at: countdown.now)
        case let .plannedBreak(plannedBreak): plannedState(plannedBreak, at: countdown.now)
        }
    }

    /// The length a start gives, as the other rows give it, or a block's
    /// shortened one, see ``shortenedLength(_:)``.
    private var length: String {
        guard case let .block(block) = item, let plan = countdown.plan,
              let shortened = shortenedLength(plan.length(of: block))
        else { return MenuBarLabel.hoursAndMinutes(TimeInterval(item.plannedMinutes * 60)) }
        return shortened
    }

    private var spokenLabel: Text {
        switch item {
        case let .block(block):
            plannedStartLabel(block, name: name, countdown: countdown)
        case let .plannedBreak(plannedBreak):
            Text("Start \(plannedBreak.breakName), \(plannedWhen(plannedBreak, at: countdown.now))")
        }
    }
}

/// What a start of a planned block gives, as the panel and the command bar
/// offer it, when it runs only until its planned end, after a pause, see
/// ``PlannedLength``: "until 9:00, 1:30 of 2:00". `nil` when it keeps its
/// planned length.
func shortenedLength(_ length: PlannedLength) -> String? {
    guard length.isShortened else { return nil }
    let minutes = MenuBarLabel.hoursAndMinutes(TimeInterval(length.minutes * 60))
    let planned = MenuBarLabel.hoursAndMinutes(TimeInterval(length.plannedMinutes * 60))
    return String(localized: "until \(timeOfDay(length.end)), \(minutes) of \(planned)")
}

/// VoiceOver's name of the start of the planned `block` of the workspace
/// `name`, as the panel offers it on `countdown`: "Start the planned Acme
/// block, due now, since 7:00", and for one that runs only until its planned
/// end, "Start the planned Acme block until 9:00, 1 hour, 30 minutes of 2
/// hours, due now, since 7:00".
@MainActor
func plannedStartLabel(_ block: TimeBlock, name: String, countdown: Countdown) -> Text {
    let when = plannedWhen(block, at: countdown.now)
    guard let length = countdown.plan?.length(of: block), length.isShortened else {
        return Text("Start the planned \(name) block, \(when)")
    }
    let minutes = spokenTime(TimeInterval(length.minutes * 60))
    let planned = spokenTime(TimeInterval(length.plannedMinutes * 60))
    return Text("Start the planned \(name) block until \(timeOfDay(length.end)), \(minutes) of \(planned), \(when)")
}

extension PlannedItem {
    /// Whether it is a planned break.
    var isBreak: Bool {
        if case .plannedBreak = self {
            return true
        }
        return false
    }
}

extension TimeBlock {
    /// A planned break's name, its note as typed, or "Break" for one with none.
    var breakName: String {
        note.isBlank ? String(localized: "Break") : note.shownName
    }
}

/// What the planned `block` is at `now`, after its issue's key when it has
/// one, as the prototype's planned row says it: "ACM-412, due now" while it
/// is due, otherwise "ACM-412, planned". A planned break has no issue, so it
/// is "due now" or "planned".
func plannedState(_ block: TimeBlock, at now: Date) -> String {
    let isDue = block.isDue(at: now)
    guard let key = block.issueLink?.issue.key else {
        return isDue ? String(localized: "due now") : String(localized: "planned")
    }
    return isDue ? String(localized: "\(key), due now") : String(localized: "\(key), planned")
}

/// When the planned `block` is, as the panel and the command bar say it at
/// `now`, after its issue's key when it has one: "ACM-412, due now, since
/// 10:30" while it is due, otherwise "ACM-412, planned at 10:30". A planned
/// break has no issue, so it is "due now, since 12:00" or "planned at 12:00".
func plannedWhen(_ block: TimeBlock, at now: Date) -> String {
    let start = timeOfDay(block.plannedStart)
    let isDue = block.isDue(at: now)
    guard let key = block.issueLink?.issue.key else {
        return isDue ? String(localized: "due now, since \(start)") : String(localized: "planned at \(start)")
    }
    return isDue
        ? String(localized: "\(key), due now, since \(start)")
        : String(localized: "\(key), planned at \(start)")
}

#Preview("Plan line") {
    // The sample plan's next item, as "Nothing running" offers it.
    VStack(spacing: 16) {
        PanelPlanLine(countdown: .preview(.idle), navigation: PanelNavigation())
    }
    .padding(20)
    .frame(width: 328)
    .panelSurface()
}
