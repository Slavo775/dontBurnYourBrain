import DontBurnCore
import Foundation
import os
import SwiftData

/// The setting "Start planned blocks", from Settings, General.
///
/// Kept in this Mac's own defaults as `plan.startPlanned`, or in memory only
/// without them, as for the sample data. A value it does not know reads as Ask.
@MainActor
@Observable
final class StartPlannedSetting {
    static let key = "plan.startPlanned"

    /// The setting's value.
    var value: AutoStart.Setting {
        didSet {
            defaults?.set(value.rawValue, forKey: Self.key)
            onChange?()
        }
    }

    /// Called after each change, so the plan is read again at once, also without defaults.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults?

    /// The setting kept in `defaults`, or in memory when it is `nil`.
    /// `launchValue`, from the Dev build's launch argument, replaces the
    /// stored value for this launch without being stored.
    init(defaults: UserDefaults?, launchValue: AutoStart.Setting? = nil) {
        self.defaults = defaults
        value = launchValue ?? AutoStart.Setting(stored: defaults?.string(forKey: Self.key))
    }
}

/// What the plan starts by itself and what Undo can take back, as the
/// setting "Start planned blocks" says. Undo is kept in memory, so a quit
/// drops it. The items that never start by themselves are kept in this
/// Mac's defaults as `planStarts.skipped` until their planned end, or in
/// memory only without them, as for the sample data. The rules are
/// ``AutoStart``'s, read at each refresh of the countdown.
@MainActor
@Observable
final class PlanStarts {
    static let skippedKey = "planStarts.skipped"

    /// The setting, which Settings, General shows.
    let setting: StartPlannedSetting
    /// The block the plan started by itself, while Undo may still take it back, or `nil`.
    private(set) var undo: PlanStartUndo?
    /// The running block's identifier at the latest refresh, or `nil`.
    private(set) var runningBlock: UUID?

    /// Whether he is at the Mac, or `nil` when the countdown is frozen, as if he were since the launch.
    @ObservationIgnored let presence: Presence?
    /// The rule as the latest refresh read it.
    @ObservationIgnored private(set) var rule: AutoStart
    /// What the rule decided at the latest refresh.
    @ObservationIgnored private(set) var decision = AutoStart.Decision.none
    /// Whether anything ran at the latest refresh, a block or a break with nothing running.
    @ObservationIgnored private(set) var wasRunning = false
    /// The workspace's name of the block that ran last, or `nil` for a break with nothing running.
    @ObservationIgnored private(set) var lastRunName: String?
    @ObservationIgnored private var runningName: String?
    @ObservationIgnored private var launch = Date.distantPast
    /// The block that ran at launch, before the first settle, so a run-out while the app was quit counts.
    @ObservationIgnored private var launchBlock: TimeBlock?
    /// The items that never start by themselves, each with its planned end.
    @ObservationIgnored private var skips: [UUID: Date] = [:]
    @ObservationIgnored private let defaults: UserDefaults?

    /// The plan's starts as `setting` says, with `presence`, or as if he
    /// were at the Mac since the launch without it, keeping the skipped
    /// items in `defaults`, or in memory when it is `nil`.
    init(
        setting: StartPlannedSetting = StartPlannedSetting(defaults: nil), presence: Presence? = nil,
        defaults: UserDefaults? = nil,
    ) {
        self.setting = setting
        self.presence = presence
        self.defaults = defaults
        rule = AutoStart(setting: setting.value, timer: .idle, presence: .away)
    }

    /// When to read the plan again for a start: the end of a meeting that
    /// holds one, or when Undo closes.
    var nextCheck: Date? {
        let held: Date? = if case let .held(until) = decision {
            until
        } else {
            nil
        }
        return [held, undo?.closes].compactMap(\.self).min()
    }

    /// Notes the launch at `start`, before the first settle, with the block
    /// `running` in the store then, if any, and reads the skipped items
    /// back, removing from the defaults what is damaged or no longer due.
    func noteLaunch(at start: Date, running: TimeBlock?) {
        launch = start
        launchBlock = running
        wasRunning = running != nil
        // So a start right as it ran out while the app was quit names it.
        runningName = running?.workspace?.name
        skips = AutoStart.skips(readBack: defaults?.object(forKey: Self.skippedKey), at: start)
        skip([:], at: start)
    }

    /// Follows the timer settled at `now` to `status`, with `block` running,
    /// from `settled`, the latest settle before with no step of the user in
    /// between, and decides what `plan` starts by itself.
    func follow(_ status: TimerStatus, block: TimeBlock?, plan: DuePlan?, settled: Countdown.Settled?, at now: Date) {
        if setting.value != rule.setting {
            rule.setting = setting.value
            rule.since = now
        }
        rule.timer = status.state
        if status.state != .idle {
            rule.lastRun = nil
        } else if wasRunning {
            // A block that ran when the app quit and was settled at launch ran out by itself.
            let launchRunOut = launchBlock.flatMap { $0.state == .done ? $0.entries?.compactMap(\.end).max() : nil }
            let ranOut = settled.flatMap { AutoStart.runOut(from: $0.status, at: $0.time, to: status, at: now) }
                ?? launchRunOut
            rule.lastRun = AutoStart.LastRun(end: ranOut ?? now, ranOut: ranOut != nil)
            lastRunName = runningName
        }
        launchBlock = nil
        wasRunning = status.state != .idle
        runningName = block?.workspace?.name
        if runningBlock != block?.id {
            runningBlock = block?.id
        }
        if let undo, !undo.isOpen(at: now) {
            self.undo = nil
        }
        guard rule.setting != .ask, let plan else {
            decision = .none
            presence?.waitsForReturn = false
            return
        }
        rule.presence = presence.map { $0.read().map { .present(since: $0) } ?? .away } ?? .present(since: launch)
        decision = rule.decision(in: plan)
        presence?.waitsForReturn = decision.waiting != nil
    }

    /// Keeps `start`, the latest start by the plan, for Undo.
    func keep(_ start: PlanStartUndo) {
        undo = start
    }

    /// Drops Undo, once it was used.
    func dropUndo() {
        undo = nil
    }

    /// Forgets the latest decision before a refresh, so one that fails
    /// before it decides again starts nothing.
    func forgetDecision() {
        decision = .none
    }

    /// Never starts the planned items `items` by themselves, each until its
    /// planned end, and drops those whose end passed at `now`.
    func skip(_ items: [UUID: Date], at now: Date) {
        skips = AutoStart.kept(skips.merging(items, uniquingKeysWith: max), at: now)
        rule.skipped = Set(skips.keys)
        guard let defaults else { return }
        let value = skips.isEmpty ? nil : Dictionary(uniqueKeysWithValues: skips.map { ($0.key.uuidString, $0.value) })
        let stored = defaults.object(forKey: Self.skippedKey)
        // Written only when it changed, so a damaged value is replaced and a kept one is not written again.
        if value.map({ stored as? [String: Date] != $0 }) ?? (stored != nil) {
            defaults.set(value, forKey: Self.skippedKey)
        }
    }
}

extension Countdown {
    /// Refreshes at `now`, starts what the plan starts by itself then, and
    /// refreshes again after a start. Returns when to refresh next.
    func refreshStartingPlan(at now: Date) -> Date {
        planStarts.forgetDecision()
        let next = refresh(at: now)
        guard case let .start(item, moment, afterRunOut) = planStarts.decision else { return next }
        startByPlan(item, at: moment, afterRunOut: afterRunOut)
        return refresh(at: now)
    }

    /// Notes the launch for the plan's starts, before the first settle, reads
    /// the plan again at each change of the setting and each return, and
    /// hands the Start, Skip and Undo of the plan's notifications on.
    func followPlanStarts() {
        // Read before the first settle on purpose. Failing is fine: a run-out while quit then counts as no run-out.
        let running = try? context.map { try TimerEngine(context: $0).runningBlock() }
        planStarts.noteLaunch(at: now, running: running ?? nil)
        planStarts.setting.onChange = { [weak self] in self?.reschedule() }
        planStarts.presence?.onReturn = { [weak self] in self?.reschedule() }
        alerts?.onStartPlanned = { [weak self] in self?.start(fromAlertOf: $0) }
        alerts?.onSkipPlanned = { [weak self] in self?.skip(fromAlertOf: $0) }
        alerts?.onUndoPlanned = { [weak self] in self?.undoPlanStart(fromAlertOf: $0) }
    }

    /// The start by the plan the panel offers to undo at ``now``: while its block runs and Undo is open.
    var undoableStart: PlanStartUndo? {
        planStarts.undo.flatMap { $0.block == planStarts.runningBlock && $0.isOpen(at: now) ? $0 : nil }
    }

    /// Ends the running block now. Ending by hand never counts as running
    /// out, so what is due then never starts by itself, see ``noteStep(at:)``.
    func endBlock() {
        act("end the block") { try $0.end(at: $1) }
    }

    /// Before a step of the user at `now`, settles what ran out since the
    /// latest settle, so it counts as a run-out, never as an end by hand.
    /// What the plan starts then waits for the refresh after the step.
    func settleRunOut(at now: Date) {
        guard let settled else { return }
        let (status, then) = (settled.status, settled.time)
        let end = status.state == .idleBreak ? status.breakTimeLeft.map(then.addingTimeInterval) : status.plannedEnd
        if let end, end <= now {
            refresh(at: now)
        }
    }

    /// After a step of the user at `now` that ended what ran by hand, what
    /// was due then never starts by itself, because End means stop.
    func noteStep(at now: Date) {
        guard planStarts.wasRunning, let context, let plan else { return }
        // A read that fails counts as nothing running, so nothing starts by itself.
        let blockRuns = (try? TimerEngine(context: context).runningBlock()) != nil
        guard !blockRuns, idleBreak?.isOver(at: now) != false else { return }
        let due = (plan.plan.blocks + plan.plan.breaks).filter { $0.isDue(at: now) }
        planStarts.skip(Dictionary(due.map { ($0.id, $0.plannedInterval.end) }, uniquingKeysWith: max), at: now)
    }

    /// Undoes the latest start by the plan, while Undo is offered: the
    /// block is planned and due again, never starts by itself again, and
    /// keeps no entry, so no time is counted. A question about time away
    /// inside it goes too. Returns why nothing changed, or `nil`.
    @discardableResult
    func undoPlanStart() -> PlanStartUndoError? {
        guard let undo = planStarts.undo else { return .expired }
        // Before the step, whose refresh would otherwise start it again at once.
        planStarts.skip([undo.block: undo.plannedEnd], at: now)
        var refusal: PlanStartUndoError?
        act("undo a start by the plan", keepsTimeAway: true) { engine, now in
            do {
                try engine.undo(undo, at: now)
            } catch let error as PlanStartUndoError {
                refusal = error
                throw error
            }
        }
        guard !lastStepFailed else { return refusal ?? .notRunning }
        planStarts.dropUndo()
        if let timeAway = away?.timeAway, timeAway.start >= undo.start {
            away?.drop()
        }
        alerts?.withdrawPlanStart()
        return nil
    }

    /// The Undo of a start's notification, the owner's own click. It reads
    /// the timer again first, so it undoes nothing once the block no longer
    /// runs or the 5 minutes passed. Then a notification says why.
    func undoPlanStart(fromAlertOf id: UUID) {
        reschedule()
        guard let refusal = planStarts.undo?.block == id ? undoPlanStart() : .expired else { return }
        alerts?.notifyNothingUndone(refusal == .expired
            ? String(localized: "Undo lasts 5 minutes after the start, while the app runs.")
            : String(localized: "That block no longer runs."))
    }

    /// Starts `item` at `moment`, as the plan starts it by itself, and says
    /// what started, and, `afterRunOut`, what ran out into it.
    private func startByPlan(_ item: PlannedItem, at moment: Date, afterRunOut: Bool) {
        guard let context else { return }
        let engine = TimerEngine(context: context)
        // A start ends whatever runs, so it starts nothing unless nothing runs right now,
        // a block or a break with nothing running. A read that fails counts as something running.
        guard (try? engine.settle(at: now))?.state == .idle, idleBreak?.isOver(at: now) != false else { return }
        let started: PlanStartNotice.Item
        let until: Date
        do {
            switch item {
            case let .block(block):
                // A question about time away still to come is asked first, so the block starts after it.
                away?.lookForReturn()
                let start = try engine.start(planned: block, byPlanAt: max(moment, away?.timeAway?.end ?? moment))
                planStarts.keep(start)
                (started, until) = (.block(block.workspace?.name ?? ""), start.end)
            case let .plannedBreak(plannedBreak):
                var end = moment
                try changeBreak(with: engine, at: moment) {
                    $0 = try engine.start(plannedBreak: plannedBreak, at: moment)
                    end = $0?.end ?? moment
                }
                (started, until) = (.plannedBreak, end)
            }
        } catch {
            // Never tried again, so a refusal does not come back at every refresh.
            planStarts.skip([item.timeBlock.id: item.plannedInterval.end], at: moment)
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
                .error("Could not start a planned item by the plan: \(error.localizedDescription)")
            return
        }
        // What ran out into it: a block, by its workspace's name, or a break with nothing running.
        let ended: PlanStartNotice.Item? = afterRunOut
            ? planStarts.lastRunName.map(PlanStartNotice.Item.block) ?? .plannedBreak : nil
        alerts?.notifyPlanStart(PlanStartNotice(
            started: started, until: until, ended: ended, item: item.timeBlock.id, canUndo: started != .plannedBreak,
        ))
    }
}
