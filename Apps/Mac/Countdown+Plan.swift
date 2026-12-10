import DontBurnCore
import Foundation
import SwiftData

/// The day plan on the countdown: the sound and the notifications of a
/// planned block or break that is due, and starting one, from the panel,
/// the command bar, Today and a notification's Start. The rules are
/// ``DuePlan``'s, read at each refresh as ``plan``.
extension Countdown {
    /// What the last settle reported, and when.
    struct Settled {
        let status: TimerStatus
        let rhythm: FocusRhythm?
        let time: Date
    }

    /// Today's time off and plan, read from `context` at `now`.
    func readDay(in context: ModelContext, at now: Date) throws -> (DayOff, DuePlan) {
        let dayOff = try readDayOff(in: context, at: now)
        return try (dayOff, DuePlan(dayOff, in: context, calendar: .current))
    }

    /// Plays the sound of an alert whose moment passed since the last settle,
    /// one when several did, the timer's before a planned block's, and
    /// replans the pending notifications, the planned blocks' too.
    func announce(_ status: TimerStatus, rhythm: FocusRhythm?, workspace: String, at now: Date) {
        defer { settled = Settled(status: status, rhythm: rhythm, time: now) }
        guard let alerts else { return }
        let settings = alerts.settings
        if let settled, let kind = settings.sound(among: [
            AlertKind.due(from: settled.status, rhythm: settled.rhythm, at: settled.time, to: status, at: now),
            plan?.isAnnounced(since: settled.time) == true ? .plannedBlockDue : nil,
        ]) {
            alerts.play(kind)
        }
        let timer = PlannedAlert.plan(for: status, rhythm: rhythm, workspace: workspace, settings: settings, at: now)
        alerts.schedule(timer, at: now)
        alerts.schedule(due: plan?.alerts(notifying: settings) ?? [], at: now)
    }

    /// Starts the planned `block` now, through ``TimerEngine/start(planned:at:)``:
    /// whatever runs ends first, and a block no longer planned is refused,
    /// which ``lastStepFailed`` then says. A start for a workspace that is
    /// off asks first where it is made. This only starts.
    func start(planned block: TimeBlock) {
        startBlock { try $0.start(planned: block, at: $1) }
    }

    /// The Start of the notification of the planned block or break `id`,
    /// the owner's own click. The plan is read again first, so an item
    /// removed, started or moved so it is not due starts nothing, and
    /// neither does a block whose workspace is off now. Then a notification
    /// says why.
    func start(fromAlertOf id: UUID) {
        reschedule()
        switch plan?.start(fromAlertOf: id) ?? .notDue {
        case let .start(block):
            start(planned: block)
            if lastStepFailed {
                alerts?.notifyPlanNotStarted(String(localized: "This block is no longer planned."))
            }
        case let .takeBreak(plannedBreak):
            start(plannedBreak: plannedBreak)
            if lastStepFailed {
                alerts?.notifyPlanNotStarted(String(localized: "This break is no longer planned."))
            }
        case .notDue:
            alerts?.notifyPlanNotStarted(String(localized: "That planned item is no longer due."))
        case let .outOfOffice(workspace):
            alerts?.notifyPlanNotStarted(String(
                localized: "\(workspace.name.shownName) is out of office now. Start it in the panel to work anyway.",
            ))
        }
    }
}
