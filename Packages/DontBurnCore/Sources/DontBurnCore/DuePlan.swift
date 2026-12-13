import Foundation
import SwiftData

/// Today's plan as the app offers it at one moment: the planned item the
/// panel offers, the planned block the command bar offers, the items the
/// expanded panel lists, and when each is announced as due.
///
/// A snapshot, like ``DayPlan``: read it again after a change. It only
/// tells and asks. A start goes through ``TimerEngine/start(planned:at:)``,
/// for a block or a break, when the user asks, or by itself when his
/// setting says so, see ``AutoStart``. Nothing is stored but a
/// break's mark that it was started: due, the moment of an announcement and
/// whether it was made are derived from the plan, the meetings that count
/// and the time off at each moment. A planned break that was started is
/// offered and announced no more. With no planned item today it offers,
/// lists and announces nothing, so the app looks as it does without a plan.
public struct DuePlan {
    /// What the Start of a planned block's notification does, see
    /// ``start(fromAlertOf:)``.
    public enum AlertStart {
        /// Start the block: it is still planned and due.
        case start(TimeBlock)
        /// Start the planned break: it is still on the plan, due and never started.
        case takeBreak(TimeBlock)
        /// Start nothing: the block was removed, started, or moved so it is not due.
        case notDue
        /// Start nothing: the block's workspace is off now, and only a start
        /// in the app can confirm working anyway.
        case outOfOffice(Workspace)
    }

    /// Today's plan, with the meetings that count.
    public let plan: DayPlan
    /// Today's time off, read at the plan's moment.
    let dayOff: DayOff
    /// When work last went on before the plan's moment, see
    /// ``PlannedLength/lastWorked(before:in:)``.
    let lastWorked: Date?

    /// The plan `plan` with today's time off `dayOff`, both read at the same
    /// moment, and `lastWorked`, when work last went on before it as
    /// ``PlannedLength/lastWorked(before:in:)`` reads it, `nil` for none.
    public init(_ plan: DayPlan, dayOff: DayOff, lastWorked: Date? = nil) {
        self.plan = plan
        self.dayOff = dayOff
        self.lastWorked = lastWorked
    }

    /// Today's plan read from `context` at the moment `dayOff` was read at,
    /// around the meetings that count in it, or none without a calendar, in
    /// `calendar`, with when work last went on before that moment.
    public init(_ dayOff: DayOff, in context: ModelContext, calendar: Calendar) throws {
        let day = dayOff.meetings ?? MeetingDay(dayOff.now, in: calendar, events: [], choices: CalendarChoices([]))
        try self.init(
            DayPlan(day, in: context, now: dayOff.now), dayOff: dayOff,
            lastWorked: PlannedLength.lastWorked(before: dayOff.now, in: context),
        )
    }

    /// The moment it was read at.
    public var now: Date {
        plan.now
    }

    /// The planned block offered, breaks left out, as the command bar offers
    /// it: the one due at ``now``, else the next of today that has not
    /// started, or `nil`. Starting the next one early counts its length from
    /// the start, as ``TimerEngine/start(planned:at:)`` says. The panel
    /// offers ``offeredItem``, breaks included.
    public var offered: TimeBlock? {
        plan.due ?? plan.blocks.first { $0.plannedStart > now }
    }

    /// The planned item offered, a block or a break: the one due at ``now``,
    /// the earliest when several are, else the next of today that has not
    /// started, or `nil`. A planned break that was started is not offered,
    /// see ``SchemaV12/TimeBlock/isDue(at:)``. Starting one early counts
    /// its length from the start, a break's too.
    public var offeredItem: PlannedItem? {
        let items = (plan.blocks.map(PlannedItem.block) + breaksOffered.map(PlannedItem.plannedBreak))
            .sorted { $0.plannedStart < $1.plannedStart }
        return items.first { $0.isDue(at: now) } ?? items.first { $0.plannedStart > now }
    }

    /// The planned blocks that are not over at ``now``, due or still ahead,
    /// by planned start: the expanded panel's "Today" lists them.
    public var ahead: [TimeBlock] {
        plan.blocks.filter { $0.plannedInterval.end > now }
    }

    /// The planned breaks never started that are not over at ``now``, due or
    /// still ahead, by planned start: the expanded panel's "Today" lists them.
    public var breaksAhead: [TimeBlock] {
        breaksOffered.filter { $0.plannedInterval.end > now }
    }

    /// The planned breaks that may still be offered: those never started.
    private var breaksOffered: [TimeBlock] {
        plan.breaks.filter { !$0.isStarted }
    }

    /// How long the planned `block` runs when started at ``now``, as
    /// ``TimerEngine/start(planned:at:)`` gives it: the length the panel,
    /// its "Today" and the command bar offer. A planned break keeps its own
    /// length, so this is for blocks alone.
    public func length(of block: TimeBlock) -> PlannedLength {
        length(plannedFrom: block.plannedStart, minutes: block.plannedMinutes)
    }

    /// How long a block planned from `start` for `minutes` runs when started
    /// at ``now``, as ``length(of:)`` says, such as one changed in its form
    /// that Start now saves first.
    public func length(plannedFrom start: Date, minutes: Int) -> PlannedLength {
        PlannedLength(plannedStart: start, plannedMinutes: minutes, startingAt: now, lastWorked: lastWorked)
    }

    /// When the length of a due block's start changes: when the pause
    /// passes ``PlannedLength/pauseLimit`` while a block is due, and, after
    /// such a pause, each time the due block's planned end comes a minute nearer.
    private var lengthChanges: [Date] {
        // Work still open reads as ``now``, and its pause starts only once it ends, which reads the plan again.
        let pauseEnd = lastWorked.flatMap { $0 == now ? nil : $0.addingTimeInterval(PlannedLength.pauseLimit) }
        let pauseEnds = pauseEnd.map { end in plan.blocks.contains { $0.isDue(at: end) } ? [end] : [] } ?? []
        guard let due = plan.due, PlannedLength.isLongPause(since: lastWorked, at: now) else { return pauseEnds }
        let minutes = length(of: due).minutes
        return pauseEnds + [due.plannedInterval.end.addingTimeInterval(-TimeInterval(minutes - 1) * 60)]
    }

    /// The item the compact panel's "Nothing running" page offers above its
    /// quick start rows, which a click, Return and the keypad's Enter start,
    /// or `nil` when the page shows no such line: while a block or a break
    /// runs, as `isRunning` says, with no active workspace, as
    /// `hasWorkspaces` says, and on a quiet day, whose own page shows
    /// instead, see ``DayOff/isQuiet``. Otherwise ``offeredItem``.
    public func panelOffer(isRunning: Bool, hasWorkspaces: Bool) -> PlannedItem? {
        isRunning || !hasWorkspaces || dayOff.isQuiet ? nil : offeredItem
    }

    /// The expanded panel's "Today", `rows`, without the planned item that
    /// the plan line above it shows, so it shows once: see
    /// ``panelOffer(isRunning:hasWorkspaces:)``, whose arguments these are.
    /// While a block or a break runs there is no plan line, and every row stays.
    public func panelToday(_ rows: [DayTimeline.Row], isRunning: Bool, hasWorkspaces: Bool) -> [DayTimeline.Row] {
        guard let offer = panelOffer(isRunning: isRunning, hasWorkspaces: hasWorkspaces) else { return rows }
        return rows.filter { $0.plannedItem?.id != offer.id }
    }

    /// The announcements of today's planned blocks and breaks, by moment,
    /// those that passed included.
    ///
    /// An item is announced at its planned start, or, when that falls in a
    /// meeting that counts, at the end of the meetings that hold it, the
    /// meetings that touch or overlap counted as one. Its moment must lie
    /// before its planned end, so an item a meeting covers to its end is
    /// never announced. None is announced on a quiet day, see
    /// ``DayOff/isQuiet``. A block whose project's time is not tracked is
    /// not announced, as the app does not even ask then, nor one whose
    /// workspace is off at its moment, or off all day, see
    /// ``WorkspaceOff/allDay``, so a block after the hours of an Out of
    /// office that covers the working day stays quiet, as every start of it
    /// asks first. A break names no workspace: it is not announced once
    /// started, nor while every workspace is off by a day off by hand. Once
    /// a moment has passed it is never announced again, as it lies behind
    /// every later moment.
    public var announcements: [DueBlockAlert] {
        guard !dayOff.isQuiet else { return [] }
        let blocks = plan.blocks.compactMap { block -> DueBlockAlert? in
            guard let workspace = block.workspace, block.project?.isTimeTracked != false else { return nil }
            let planned = block.plannedInterval
            let moment = moment(of: planned)
            guard moment < planned.end, dayOff.off(workspace.id) != .allDay,
                  dayOff.active?.isOff(workspace.id, at: moment) != true
            else { return nil }
            return DueBlockAlert(block: block.id, date: moment, workspace: workspace.name, planned: planned)
        }
        let breaks = breaksOffered.compactMap { plannedBreak -> DueBlockAlert? in
            let planned = plannedBreak.plannedInterval
            let moment = moment(of: planned)
            guard moment < planned.end, dayOff.active?.isOff(nil, at: moment) != true else { return nil }
            return DueBlockAlert(block: plannedBreak.id, date: moment, workspace: "", planned: planned, isBreak: true)
        }
        return (blocks + breaks).sorted { $0.date < $1.date }
    }

    /// When an item planned for `planned` is announced: at its start, or at
    /// the end of the meetings that count and hold it.
    private func moment(of planned: DateInterval) -> Date {
        plan.day.busy.first { $0.start <= planned.start && planned.start < $0.end }?.end ?? planned.start
    }

    /// The notifications that should be waiting at ``now``: each
    /// announcement still ahead, when `settings` has its notification on.
    public func alerts(notifying settings: AlertSettings) -> [DueBlockAlert] {
        guard settings.notifications.contains(.plannedBlockDue) else { return [] }
        return announcements.filter { $0.date > now }
    }

    /// Whether a block was announced after `then`, the latest settle before,
    /// and by ``now``, and is still due, so its sound plays. A moment more
    /// than ``AlertKind/maximumSoundDelay`` before ``now`` plays none, and
    /// neither does the item `waiting`, which waits for the user's return to
    /// start by itself, see ``AutoStart``: its start plays it.
    public func isAnnounced(since then: Date, except waiting: UUID? = nil) -> Bool {
        let earliest = max(then, now.addingTimeInterval(-AlertKind.maximumSoundDelay))
        return announcements.contains {
            $0.block != waiting && $0.date > earliest && $0.date <= now && now < $0.planned.end
        }
    }

    /// The announced planned blocks the app reminds of at ``now``, by moment:
    /// those whose announcement came by ``now`` and that are still due, see
    /// ``announcements``, so card #134's rules hold here too. None unless
    /// `timer` is ``TimerState/idle``, so none while a block runs or is
    /// paused, or a break with nothing running counts down, and none in
    /// `skipped`, the items the user skipped, whose start was undone or that
    /// were due when he ended what ran by hand, see ``AutoStart/skipped``.
    /// None whose workspace is off at ``now``, as
    /// ``start(fromAlertOf:)`` reads it, and none while a counted meeting
    /// runs at ``now``, which holds them to its end. A planned break is never
    /// reminded of: its one notification is all. The menu bar shows the first as due.
    public func reminded(timer: TimerState, skipped: Set<UUID>) -> [DueBlockAlert] {
        plan.day.busy.contains { $0.start <= now && now < $0.end } ? [] : remindable(timer: timer, skipped: skipped)
    }

    /// The planned block the menu bar shows as due at ``now``: the first of
    /// ``reminded(timer:skipped:)``, or `nil`.
    public func remindedBlock(timer: TimerState, skipped: Set<UUID>) -> TimeBlock? {
        reminded(timer: timer, skipped: skipped).first.flatMap { alert in plan.blocks.first { $0.id == alert.block } }
    }

    /// The blocks of ``reminded(timer:skipped:)`` with a reminder moment
    /// after `then`, the latest settle before, and by ``now``, see
    /// ``reminder(of:after:)``: each is announced again now, once, however
    /// many moments passed, such as while the Mac slept.
    public func reminders(since then: Date, timer: TimerState, skipped: Set<UUID>) -> [DueBlockAlert] {
        reminded(timer: timer, skipped: skipped).filter { reminder(of: $0, after: then).map { $0 <= now } ?? false }
    }

    /// The next moment after ``now`` when a block of
    /// ``reminded(timer:skipped:)`` is announced again, or `nil`, also while
    /// a counted meeting holds it: then the meeting's end, see ``reminder(of:after:)``.
    public func nextReminder(timer: TimerState, skipped: Set<UUID>) -> Date? {
        remindable(timer: timer, skipped: skipped).compactMap { reminder(of: $0, after: now) }.min()
    }

    /// The next moment after `moment` when the block `alert` announces is
    /// reminded of, before its planned end, or `nil`: the next on its grid,
    /// see ``DueBlockAlert/reminder(after:)``, but one that a counted meeting
    /// holds comes at the meeting's end, as an announcement does. So does one
    /// that a meeting running at `moment` held at or before it. Never for a break.
    func reminder(of alert: DueBlockAlert, after moment: Date) -> Date? {
        guard !alert.isBreak else { return nil }
        // Meetings that touch or overlap are one stretch, so a held moment comes once, at the end of them all.
        func meeting(at moment: Date) -> DateInterval? {
            plan.day.busy.first { $0.start <= moment && moment < $0.end }
        }
        let next = meeting(at: moment).flatMap { alert.hasReminder(in: $0) ? $0.end : nil }
            ?? alert.reminder(after: moment).map { meeting(at: $0)?.end ?? $0 }
        return next.flatMap { $0 < alert.planned.end ? $0 : nil }
    }

    /// ``reminded(timer:skipped:)`` with no meeting holding them.
    private func remindable(timer: TimerState, skipped: Set<UUID>) -> [DueBlockAlert] {
        guard timer == .idle else { return [] }
        return announcements.filter { alert in
            guard !alert.isBreak, !skipped.contains(alert.block), alert.date <= now, now < alert.planned.end,
                  let workspace = plan.blocks.first(where: { $0.id == alert.block })?.workspace
            else { return false }
            return dayOff.off(workspace.id)?.asksBeforeStart != true
        }
    }

    /// The next moment after `moment` when what the plan offers or announces
    /// changes: a planned block's or a break's start or end, an
    /// announcement, or a change of the length a due block's start gives, see
    /// ``length(of:)``, as seen from ``now``. `nil` when none lies ahead today.
    /// The reminders are left out: see ``nextReminder(timer:skipped:)``.
    public func nextChange(after moment: Date) -> Date? {
        let items = plan.blocks.map(\.plannedInterval) + breaksOffered.map(\.plannedInterval)
        let moments = items.flatMap { [$0.start, $0.end] } + announcements.map(\.date) + lengthChanges
        return moments.filter { $0 > moment }.min()
    }

    /// What the Start of the notification of the planned block or break `id`
    /// does at ``now``. The item is read again here: one that was removed,
    /// started, or moved so it is not due, starts nothing. Nor does a block
    /// whose workspace is off now, see ``WorkspaceOff/asksBeforeStart``.
    public func start(fromAlertOf id: UUID) -> AlertStart {
        if let plannedBreak = plan.breaks.first(where: { $0.id == id && $0.isDue(at: now) }) {
            return .takeBreak(plannedBreak)
        }
        guard let block = plan.blocks.first(where: { $0.id == id && $0.isDue(at: now) }),
              let workspace = block.workspace
        else { return .notDue }
        return dayOff.off(workspace.id)?.asksBeforeStart == true ? .outOfOffice(workspace) : .start(block)
    }
}

/// The announcement that a planned block or break is due: when it comes,
/// and what its notification says. One per item, so each has its own
/// notification, and one that is shown stays while the next is planned.
public struct DueBlockAlert: Equatable, Sendable {
    /// The item's identifier, which its notification and its Start carry.
    public let block: UUID
    /// When it is announced.
    public let date: Date
    /// The block's workspace name, as typed, which the text names, or empty
    /// for a break. A break's own name is never in a notification.
    public let workspace: String
    /// The item's planned time, from its start to its end.
    public let planned: DateInterval
    /// Whether it announces a planned break, otherwise a planned block.
    public let isBreak: Bool

    /// The announcement of `block` at `date`, in `workspace`, planned for
    /// `planned`, a break when `isBreak`.
    public init(block: UUID, date: Date, workspace: String, planned: DateInterval, isBreak: Bool = false) {
        self.block = block
        self.date = date
        self.workspace = workspace
        self.planned = planned
        self.isBreak = isBreak
    }

    /// How long after its announcement, and after each reminder, a planned
    /// block that is still due is announced again, see
    /// ``DuePlan/reminded(timer:skipped:)``.
    public static let reminderInterval: TimeInterval = 10 * 60

    /// The first moment after `moment` on its grid of reminders, a whole
    /// ``reminderInterval`` after ``date`` and never at it, while that lies
    /// before its planned end, or `nil`. Always `nil` for a break. A counted
    /// meeting may hold it, see ``DuePlan/reminder(of:after:)``.
    public func reminder(after moment: Date) -> Date? {
        guard !isBreak else { return nil }
        let next = gridMoment(step(after: moment))
        return next < planned.end ? next : nil
    }

    /// Whether a moment on its grid lies in `interval`, its start included.
    func hasReminder(in interval: DateInterval) -> Bool {
        let step = step(after: interval.start)
        return step > 1 && gridMoment(step - 1) == interval.start || gridMoment(step) < interval.end
    }

    /// The moment `step` whole intervals after ``date``.
    private func gridMoment(_ step: Int) -> Date {
        date.addingTimeInterval(Double(step) * Self.reminderInterval)
    }

    /// The first step on its grid, 1 at least, whose moment lies after `moment`.
    private func step(after moment: Date) -> Int {
        // Rounded down, then stepped on, so the moment is computed the same way however it is asked for.
        var step = max(1, Int((moment.timeIntervalSince(date) / Self.reminderInterval).rounded(.down)))
        while gridMoment(step) <= moment {
            step += 1
        }
        return step
    }

    /// Whether `plan`, made for `now`, needs other notifications than
    /// `previous`, the plan asked for before it, as
    /// ``PlannedAlert/isChange(from:to:at:)`` says for the timer's alerts.
    public static func isChange(from previous: [Self], to plan: [Self], at now: Date) -> Bool {
        isRequestChange(from: previous, to: plan, at: now, date: \.date) { $0.showsSame(as: $1) }
    }

    /// What replacing the requests of `pending` with those of `plan` at `now`
    /// leaves pending, and the blocks whose requests the removal must spare,
    /// as ``PlannedAlert/replacing(_:with:at:)`` says for the timer's alerts,
    /// one request per block in place of one per kind.
    public static func replacing(
        _ pending: [Self], with plan: [Self], at now: Date,
    ) -> (pending: [Self], spared: Set<UUID>) {
        replacingRequests(pending, with: plan, at: now, date: \.date, request: \.block)
    }

    private func showsSame(as other: Self) -> Bool {
        block == other.block && workspace == other.workspace && planned == other.planned && isBreak == other.isBreak
            && date.timeIntervalSinceReferenceDate.rounded() == other.date.timeIntervalSinceReferenceDate.rounded()
    }
}
