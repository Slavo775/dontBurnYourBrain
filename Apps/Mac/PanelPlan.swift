import DontBurnCore
import SwiftUI

// The day plan in the panel: the planned block above the quick start rows,
// and the planned rows of the expanded panel's "Today". Each starts its block
// through ``PanelNavigation/startPlanned(_:with:)``, asking first while its
// workspace is off. With no plan they are left out, so the panel looks as it
// does without one.

/// Above the quick start rows on "Nothing running": the planned block that
/// is due, or else the next of today, with its start time. A click, Return or
/// the keypad's Enter start it. Left out while the page offers none, see
/// ``DuePlan/panelOffer(isRunning:hasWorkspaces:)``.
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
                        Text(when)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .lineLimit(1)
                    }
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

/// One planned row of the expanded panel's "Today", as its other rows: the
/// start, a bar in the workspace's color, the workspace over "due" or
/// "planned", with the issue's key, and the length. A click starts it.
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
                RoundedRectangle(cornerRadius: 2)
                    .fill(block.workspace?.color.color ?? Color.muted)
                    .frame(width: 4, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .fontWeight(.semibold)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Text(blockLength(block.plannedMinutes))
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
    }

    private var name: String {
        block.workspace?.name.shownName ?? ""
    }

    /// "due" or "planned", after the issue's key when it has one: "ACM-412, due".
    private var detail: String {
        let state = block.isDue(at: countdown.now) ? String(localized: "due") : String(localized: "planned")
        return block.issueLink.map { "\($0.issue.key), \(state)" } ?? state
    }
}

/// When the planned `block` is, as the panel says it at `now`: "Due since
/// 10:30" while it is due, otherwise "Next at 10:30".
func plannedWhen(_ block: TimeBlock, at now: Date) -> String {
    let start = timeOfDay(block.plannedStart)
    return block.isDue(at: now) ? String(localized: "Due since \(start)") : String(localized: "Next at \(start)")
}
