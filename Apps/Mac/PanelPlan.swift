import DontBurnCore
import SwiftUI

// The day plan in the panel: the planned block above the quick start rows,
// and the planned rows of the expanded panel's "Today". Each starts its block
// through ``PanelNavigation/startPlanned(_:with:)``, asking first while its
// workspace is off. With no plan they are left out, so the panel looks as it
// does without one.

/// Above the quick start rows on "Nothing running": the planned block that
/// is due, or else the next of today, drawn as a quick start row, with "due
/// now" or "planned" under its name and its start time where a row has its
/// key. A click, Return or the keypad's Enter start it. Left out while the
/// page offers none, see ``DuePlan/panelOffer(isRunning:hasWorkspaces:)``.
struct PanelPlanLine: View {
    let countdown: Countdown
    let navigation: PanelNavigation

    var body: some View {
        if let block = countdown.plan?.panelOffer(
            isRunning: countdown.panel != nil, hasWorkspaces: !countdown.workspaces.isEmpty,
        ), let workspace = block.workspace {
            // Hatched while its start asks first, as the workspace's own row.
            let isOff = countdown.dayOff.off(workspace.id)?.asksBeforeStart == true
            let when = plannedWhen(block, at: countdown.now)
            Button {
                navigation.startPlanned(block, with: countdown)
            } label: {
                StartRow(key: nil, isDefault: true, hatching: isOff ? workspace.color : nil) {
                    WorkspaceDot(color: workspace.color, isOutlined: isOff)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(workspace.name.shownName)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                            Text(blockLength(block.plannedMinutes))
                                .foregroundStyle(Color.muted)
                                .fixedSize()
                        }
                        Text(plannedState(block, at: countdown.now))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    // Whole, so a long name or key is cut before the time.
                    Text(timeOfDay(block.plannedStart))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Color.muted)
                        .fixedSize()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Start the planned \(workspace.name.shownName) block, \(when)"))
            if navigation.planStartFailed {
                Text("This block is no longer planned.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.bad)
            }
        }
    }
}

/// One planned row of the expanded panel's "Today", as the prototype's
/// planned `m-ev`: the start, a dashed bar in the workspace's color, the
/// workspace over "due now" or "planned", with the issue's key, and the
/// length as the other rows give it. A click starts it.
struct PanelPlannedRow: View {
    let block: TimeBlock
    let countdown: Countdown
    let navigation: PanelNavigation

    var body: some View {
        Button {
            navigation.startPlanned(block, with: countdown)
        } label: {
            HStack(spacing: 10) {
                Text(timeOfDay(block.plannedStart))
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
                .stroke(block.workspace?.color.color ?? Color.muted, style: StrokeStyle(lineWidth: 4, dash: [4, 4]))
                .frame(width: 4, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .fontWeight(.semibold)
                    Text(plannedState(block, at: countdown.now))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(MenuBarLabel.hoursAndMinutes(TimeInterval(block.plannedMinutes * 60)))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .fixedSize()
            }
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Start the planned \(name) block, \(plannedWhen(block, at: countdown.now))"))
        .accessibilityAddTraits(.isButton)
    }

    private var name: String {
        block.workspace?.name.shownName ?? ""
    }
}

/// What the planned `block` is at `now`, after its issue's key when it has
/// one, as the prototype's planned row says it: "ACM-412, due now" while it
/// is due, otherwise "ACM-412, planned".
func plannedState(_ block: TimeBlock, at now: Date) -> String {
    let isDue = block.isDue(at: now)
    guard let key = block.issueLink?.issue.key else {
        return isDue ? String(localized: "due now") : String(localized: "planned")
    }
    return isDue ? String(localized: "\(key), due now") : String(localized: "\(key), planned")
}

/// When the planned `block` is, as the panel and the command bar say it at
/// `now`, after its issue's key when it has one: "ACM-412, due now, since
/// 10:30" while it is due, otherwise "ACM-412, planned at 10:30".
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
    // The sample plan's next block, Globex, as "Nothing running" offers it.
    VStack(spacing: 16) {
        PanelPlanLine(countdown: .preview(.idle), navigation: PanelNavigation())
    }
    .padding(20)
    .frame(width: 328)
    .panelSurface()
}
