import DontBurnCore
import SwiftUI

/// The running block or break, its four quick actions and End block, the list
/// of workspaces to switch to, the break's lengths, the issue picker, the form
/// that says something of an issue, the question before a start for a
/// workspace that is off, or, when nothing runs, the quick start list, the day
/// off, and the custom block form. A start by the plan to undo, then a question
/// about time away, or else one about a meeting, wait above the main page, and
/// what was said of the last block's issue, or can be, under it. The compact
/// panel's content, and the expanded panel's left column, each `section` of it
/// in its place, see ``FittedColumn``.
struct TimerPart: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    /// The sessions, whose issues and trackers the issue picker offers.
    let sessions: SessionColumn
    let section: PanelSection

    var body: some View {
        if section == .top, navigation.page == .main {
            PlanUndoLines(countdown: countdown)
            if let away = countdown.away?.timeAway {
                // At the top, where he looks first when he opens the panel.
                AwayQuestionView(away: away, countdown: countdown, navigation: navigation, sessions: sessions)
            } else {
                // One question at a time, so the panel never grows by two.
                MeetingQuestionView(countdown: countdown, navigation: navigation, sessions: sessions)
            }
        }
        if navigation.page == .issue, let picker = navigation.issuePicker {
            if section == .middle {
                IssuePickerView(
                    picker: picker, close: navigation.closeIssuePicker, take: navigation.takeIssueRow,
                    isForSession: false, intro: navigation.issueIntro, project: picker.taskProject,
                )
                // The list scrolls inside a fixed height, so the panel does not grow with it, and less under the cap.
                .frame(minHeight: 0, idealHeight: 360, maxHeight: 360)
            }
        } else if navigation.page == .issueStep, let step = navigation.issueSteps.open {
            IssueStepPage(step: step, navigation: navigation, section: section)
        } else if navigation.page == .breakLength {
            BreakLengthList(
                countdown: countdown, navigation: navigation, picks: countdown.recentBreakNotes, section: section,
            )
        } else if navigation.page == .confirmStart, let pending = navigation.pendingStart {
            ConfirmStartView(pending: pending, countdown: countdown, navigation: navigation, section: section)
        } else if let panel = countdown.panel {
            if navigation.page == .switching {
                WorkspaceList(title: "Switch to", countdown: countdown, navigation: navigation, section: section)
            } else if section == .top {
                RunningBlock(panel: panel, countdown: countdown, navigation: navigation, sessions: sessions)
            }
        } else if navigation.page == .customBlock {
            CustomBlockForm(countdown: countdown, navigation: navigation, sessions: sessions, section: section)
        } else if countdown.hasStore, countdown.workspaces.isEmpty {
            NoWorkspaces(navigation: navigation, section: section)
        } else if countdown.dayOff.isQuiet {
            DayOffPart(countdown: countdown, navigation: navigation, section: section)
        } else {
            WorkspaceList(title: "Nothing running", countdown: countdown, navigation: navigation, section: section)
        }
        if section == .middle, navigation.page == .main {
            // Below the actions and the rows, so they keep their places.
            IssueStepLines(countdown: countdown, navigation: navigation, sessions: sessions)
        }
        if section == .middle, countdown.panel != nil, countdown.alerts?.isAskingPermission == true {
            // Below the actions, so they keep their places.
            Text("Allow notifications for blocks, breaks and agents")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
