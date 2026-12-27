import DontBurnCore
import SwiftUI

/// A line at the top of the panel's main page about what the plan did by
/// itself, with Undo: a block it started, for 5 minutes from its start, or
/// the time meetings took from it, until the first of them starts. A quiet
/// outlined row, as an answer of the question about time away is. Two short
/// lines inside it, so both times stay whole in a 12-hour clock too. It takes
/// clicks only and no key, so every key of the panel keeps its meaning, and
/// VoiceOver reads it as one button. ``PlanUndoLines`` draws the line under it.
/// It also says that an issue was finished, with "Reopen", or was not, with "Open", see ``IssueStepLines``.
struct PlanStartLine: View {
    /// What the plan did.
    let title: Text
    /// When, or `nil` for no second line.
    let times: Text?
    /// What VoiceOver reads, ending in Undo, or in ``action``.
    let label: Text
    /// What a click does, in one word.
    var action: LocalizedStringKey = "Undo"
    /// Undoes it.
    let undo: () -> Void

    var body: some View {
        Button(action: undo) {
            StartRow(key: nil, isGhost: true) {
                VStack(alignment: .leading, spacing: 1) {
                    title
                        .fontWeight(.medium)
                    if let times {
                        times
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .monospacedDigit()
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                // Where a page shows a key, as an answer's effect stands.
                Text(action)
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension PlanStartLine {
    /// The line of a block the plan started by itself, from `start` to `end`.
    init(start: Date, end: Date, undo: @escaping () -> Void) {
        self.init(
            title: Text("Started by the plan"), times: Text("\(timeOfDay(start)) to \(timeOfDay(end))"),
            label: Text("Started by the plan, \(timeOfDay(start)) to \(timeOfDay(end)). Undo"), undo: undo,
        )
    }

    /// The line of the time meetings took from the plan in `adjustment`.
    init(adjustment: RoomAdjustment, undo: @escaping () -> Void) {
        let meetings = adjustment.meetings
        if meetings.count == 1, let meeting = meetings.first {
            self.init(
                title: Text("Plan adjusted for a meeting"),
                times: Text(verbatim: timeRange(meeting.start, meeting.end)),
                label: Text("\(adjustment.sentence). Undo"), undo: undo,
            )
        } else {
            self.init(
                title: Text(verbatim: adjustment.sentence), times: nil, label: Text("\(adjustment.sentence). Undo"),
                undo: undo,
            )
        }
    }
}

/// The lines of the panel's main page about what the plan did by itself:
/// the block it started while that can be undone, then the time meetings
/// took from it while that line shows at the countdown's moment, see
/// ``RoomAdjustment/isShown(at:)``. When Undo of that is refused, a
/// notification says why. Both together sit 8 pt apart, as the panel's rows
/// do, over one line that parts them from what follows, as the question's
/// line does, so the pinned top stays short under the panel's cap.
struct PlanUndoLines: View {
    let countdown: Countdown

    var body: some View {
        let started = countdown.undoableStart
        let calendars = countdown.calendars
        let adjustment = calendars?.planAdjustment.flatMap { $0.isShown(at: countdown.now) ? $0 : nil }
        // One part of the pinned top, or none, so no empty part takes the top's spacing.
        if started != nil || adjustment != nil {
            VStack(alignment: .leading, spacing: 8) {
                if let started {
                    PlanStartLine(start: started.start, end: started.end) { countdown.undoPlanStart() }
                }
                if let calendars, let adjustment {
                    PlanStartLine(adjustment: adjustment) {
                        do {
                            try calendars.undoPlanAdjustment()
                        } catch {
                            countdown.alerts?.notifyNothingUndone(planRefusal(error))
                        }
                    }
                }
            }
            .padding(.bottom, 16)
            .overlay(alignment: .bottom) {
                Color.line.frame(height: 1)
            }
        }
    }
}

extension RoomAdjustment {
    /// The line that tells of it, with the meeting's times and never its
    /// title: "Plan adjusted for a meeting 14:00–14:30", or "Plan adjusted
    /// for 2 meetings".
    var sentence: String {
        if meetings.count == 1, let meeting = meetings.first {
            String(localized: "Plan adjusted for a meeting \(timeRange(meeting.start, meeting.end))")
        } else {
            String(localized: "Plan adjusted for \(meetings.count) meetings")
        }
    }
}

#if DEBUG
#Preview("Started by the plan") {
    let start = Date(timeIntervalSince1970: 1_768_464_000)
    PlanStartLine(start: start, end: start.addingTimeInterval(2 * 60 * 60)) {}
        .padding(20)
        .frame(width: 328)
}
#endif
