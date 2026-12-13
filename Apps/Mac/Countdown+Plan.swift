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

    /// Decides what the plan starts by itself, see ``PlanStarts``, plays the
    /// sound of an alert whose moment passed since the last settle, one when
    /// several did, the timer's before a planned block's, and a start's as a
    /// planned block's, and replans the pending notifications, the planned
    /// blocks' too. A notification whose moment may bring a start by the
    /// plan is not planned ahead: the start says so instead, and an end that
    /// started nothing shows at its moment. While the start's notification
    /// is off, an end's own shows as before. A planned block still due with
    /// nothing running is announced again, silently, see
    /// ``AutoStart/reminders(in:since:)``.
    func announce(_ status: TimerStatus, rhythm: FocusRhythm?, block: TimeBlock?, at now: Date) {
        planStarts.follow(status, block: block, plan: plan, settled: settled, at: now)
        defer { settled = Settled(status: status, rhythm: rhythm, time: now) }
        guard let alerts else { return }
        let settings = alerts.settings
        let (rule, decision) = (planStarts.rule, planStarts.decision)
        // The start's notification, which an end's waits for, follows the switch of a planned item that is due.
        let startNotifies = settings.notifications.contains(.plannedBlockDue)
        if let settled, let kind = settings.sound(among: [
            AlertKind.due(from: settled.status, rhythm: settled.rhythm, at: settled.time, to: status, at: now),
            decision.isStart ? .plannedBlockDue : nil,
            plan?.isAnnounced(since: settled.time, except: decision.waiting) == true ? .plannedBlockDue : nil,
        ]) {
            alerts.play(kind)
        }
        let workspace = block?.workspace?.name ?? ""
        let timer = PlannedAlert.plan(for: status, rhythm: rhythm, workspace: workspace, settings: settings, at: now)
        alerts.schedule(timer.filter { !startNotifies || !startsAfter($0, of: status) }, at: now)
        let runsOut = status.state == .idleBreak ? status.breakTimeLeft.map(now.addingTimeInterval) : status.plannedEnd
        alerts.schedule(due: rule.scheduledAhead(plan?.alerts(notifying: settings) ?? [], runsOut: runsOut), at: now)
        if startNotifies, let settled, let plan {
            for alert in rule.reminders(in: plan, since: settled.time) {
                alerts.remind(alert)
            }
        }
        guard startNotifies, let settled, !decision.isStart, let plan,
              let end = AutoStart.runOut(from: settled.status, at: settled.time, to: status, at: now),
              rule.startsAfterRunOut(at: end, in: plan)
        else { return }
        // A break with nothing running names no workspace.
        let (kind, name): (AlertKind, String?) = settled.status.state == .idleBreak
            ? (.breakEnd, nil) : (.blockEnd, planStarts.lastRunName ?? "")
        if settings.notifications.contains(kind) {
            alerts.notifyNow(PlannedAlert(kind: kind, date: end, workspace: name))
        }
    }

    /// What the menu bar item shows at ``now`` for `status`, with `block`
    /// running and untracked time counted from `since`: the day off on a
    /// quiet day, and with nothing running the planned block that is due,
    /// see ``DuePlan/remindedBlock(timer:skipped:)``.
    func menuBarLabel(for status: TimerStatus, block: TimeBlock?, untrackedSince since: Date) -> MenuBarLabel {
        MenuBarLabel(
            status: status, workspace: block?.workspace, untrackedSince: since, at: now, isDayOff: dayOff.isQuiet,
            due: plan?.remindedBlock(timer: status.state, skipped: planStarts.rule.skipped)?.workspace,
        )
    }

    /// When to read the plan again after ``now``, with the timer in `state`:
    /// when a planned block starts, ends, is announced or reminded of, so its
    /// sound and its reminder come on time, when the length its start gives
    /// changes, so the offers show what a start gives, and for the plan's starts.
    func nextPlanCheck(timer state: TimerState) -> Date? {
        let reminder = plan?.nextReminder(timer: state, skipped: planStarts.rule.skipped)
        return [plan?.nextChange(after: now), reminder, planStarts.nextCheck].compactMap(\.self).min()
    }

    /// Whether `alert`, of the timer reporting `status`, announces the end of
    /// what runs that a planned item may start at, see ``AutoStart/startsAfterRunOut(at:in:)``.
    private func startsAfter(_ alert: PlannedAlert, of status: TimerStatus) -> Bool {
        guard let plan, alert.kind == .blockEnd || alert.kind == .breakEnd && status.state == .idleBreak else {
            return false
        }
        return planStarts.rule.startsAfterRunOut(at: alert.date, in: plan)
    }

    /// The Skip of the notification of the planned block `id`, the owner's
    /// own click: it is reminded of no more, is no longer shown as due in the
    /// menu bar and never starts by itself, until its planned end, as
    /// ``PlanStarts/skip(_:at:)`` keeps it. It stays on the plan, offered in
    /// the panel, and is missed at its end. A block no longer planned is left alone.
    func skip(fromAlertOf id: UUID) {
        reschedule()
        guard let block = plan?.plan.blocks.first(where: { $0.id == id }) else { return }
        planStarts.skip([id: block.plannedInterval.end], at: now)
        reschedule()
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
