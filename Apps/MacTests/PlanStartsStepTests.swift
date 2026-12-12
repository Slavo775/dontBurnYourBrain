import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #187: a step of the user right at a run-out the countdown has not
/// settled yet, which counts as a run-out, never as an end by hand; the name
/// of a block that ran out while the app was quit; and a decision to start
/// that never outlives the refresh that made it.
extension PlanStartsTests {
    /// Globex, run by the engine for 5 minutes until `end`, with the latest
    /// settle of `countdown` a minute before `end`, as the tick before its run-out.
    private func globexRunning(until end: Date, on countdown: Countdown, in store: ModelContainer) throws -> Workspace {
        let globex = try #require(countdown.workspaces.first { $0.name == "Globex" })
        try TimerEngine(context: store.mainContext).start(globex, minutes: 5, at: end - 5 * 60)
        countdown.refresh(at: end - 60)
        try #require(countdown.state == .working)
        return globex
    }

    @Test(arguments: [0, 60])
    func `an End at or after a run-out not settled yet counts as the run-out, so the due block starts`(
        secondsLate: Int,
    ) throws {
        let container = try store()
        let due = try dueBlock(container)
        try withDefaults { defaults in
            let countdown = countdown(container, .whenBlockEnds, defaults: defaults)
            try #require(countdown.state == .idle)
            _ = try globexRunning(until: Sample.start - TimeInterval(secondsLate), on: countdown, in: container)

            countdown.endBlock()

            #expect(try running(container) === due)
            #expect(countdown.undoableStart?.block == due.id)
            #expect(defaults.object(forKey: PlanStarts.skippedKey) == nil)
        }
    }

    @Test func `ending a break with nothing running right after it ran out counts as the run-out too`() throws {
        let container = try store()
        let due = try dueBlock(container)
        let countdown = countdown(container, .whenBlockEnds)
        let engine = TimerEngine(context: container.mainContext)
        let start = Sample.start - 6 * 60
        try countdown.changeBreak(with: engine, at: start) {
            try QuickAction.startBreak(minutes: 5, with: engine, idleBreak: &$0, at: start)
        }
        countdown.refresh(at: Sample.start - 2 * 60)
        try #require(countdown.state == .idleBreak)

        countdown.perform(.breakOrEndBreak)

        #expect(try running(container) === due)
    }

    @Test func `a switch right after a run-out keeps the new block over the start the run-out decided`() throws {
        let container = try store()
        let due = try dueBlock(container)
        try withDefaults { defaults in
            let countdown = countdown(container, .whenBlockEnds, defaults: defaults)
            let globex = try globexRunning(until: Sample.start, on: countdown, in: container)

            countdown.start(globex)

            let block = try running(container)
            #expect(block?.workspace === globex)
            #expect(block?.plannedStart == Sample.start)
            #expect(due.state == .planned)
            #expect(countdown.undoableStart == nil)
            // A switch is no end by hand.
            #expect(defaults.object(forKey: PlanStarts.skippedKey) == nil)
        }
    }

    @Test func `forgetting the decision leaves nothing to start when the refresh after fails`() throws {
        let container = try store()
        let plan = try #require(countdown(container, .ask).plan)
        let planStarts = PlanStarts(setting: StartPlannedSetting(defaults: nil, launchValue: .atTheirTime))
        planStarts.noteLaunch(at: Sample.start, running: nil)
        planStarts.follow(.idle, block: nil, plan: plan, settled: nil, at: Sample.start)
        try #require(planStarts.decision.isStart)

        planStarts.forgetDecision()

        #expect(planStarts.decision == AutoStart.Decision.none)
        #expect(planStarts.nextCheck == nil)
    }

    @Test(arguments: ["Acme", ""])
    func `a block that ran out while the app was quit is named as what ran into the plan's start`(
        name: String,
    ) throws {
        let container = try store(.lunch)
        let acme = try #require(countdown(container, .ask).workspaces.first { $0.name == "Acme" })
        acme.name = name
        // It runs out at the lunch break's planned start, 10 minutes before the launch.
        try TimerEngine(context: container.mainContext).start(acme, minutes: 5, at: Sample.start - 15 * 60)

        let countdown = countdown(container, .whenBlockEnds)

        #expect(countdown.state == .idleBreak)
        #expect(countdown.planStarts.lastRunName == name)
    }
}
