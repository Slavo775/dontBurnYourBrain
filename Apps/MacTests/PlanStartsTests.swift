import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #187: planned blocks that start by themselves, as the countdown
/// takes them, on the sample data with the sample plan's due block, Acme
/// from 10 minutes before the sample's start for 30 minutes, frozen at the
/// sample's start. A frozen countdown gives no alerts, as without the
/// notification permission, and takes him as here since the launch. Each
/// test with defaults has a suite of its own, removed when it ends.
@MainActor
struct PlanStartsTests {
    private let name = "PlanStartsTests.\(UUID().uuidString)"

    /// A store in memory with the sample data and `plan`.
    private func store(_ plan: SamplePlan = .due) throws -> ModelContainer {
        let container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        try plan.apply(to: container.mainContext, now: Sample.start)
        return container
    }

    /// A countdown on `container` frozen at `time`, with `setting`, keeping the skipped items in `defaults`.
    private func countdown(
        _ container: ModelContainer, _ setting: AutoStart.Setting, defaults: UserDefaults? = nil,
        at time: Date = Sample.start, timeAway: TimeAway? = nil,
    ) -> Countdown {
        Countdown(
            container: container, fixedTime: time, timeAway: timeAway,
            planStarts: PlanStarts(
                setting: StartPlannedSetting(defaults: nil, launchValue: setting), defaults: defaults,
            ),
        )
    }

    /// The planned block due at the sample's start.
    private func dueBlock(_ container: ModelContainer) throws -> TimeBlock {
        try #require(countdown(container, .ask).plan?.plan.due)
    }

    private func running(_ container: ModelContainer) throws -> TimeBlock? {
        try TimerEngine(context: container.mainContext).runningBlock()
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test(arguments: [AutoStart.Setting.ask, .whenBlockEnds])
    func `with Ask, and when the block before ends with nothing running, a due block is only offered`(
        setting: AutoStart.Setting,
    ) throws {
        let container = try store()
        let due = try dueBlock(container)
        let countdown = countdown(container, setting)

        #expect(countdown.state == .idle)
        #expect(countdown.plan?.offered === due)
        #expect(countdown.undoableStart == nil)
        #expect(due.state == .planned)
    }

    @Test
    func `at their time the due block starts at launch with no notifications, and the panel offers Undo`() throws {
        let container = try store()
        let due = try dueBlock(container)
        let countdown = countdown(container, .atTheirTime)

        #expect(countdown.state == .working)
        #expect(try running(container) === due)
        #expect(due.plannedStart == Sample.start)
        #expect(due.keptPlannedStart == Sample.start.addingTimeInterval(-600))
        #expect(due.keptPlannedMinutes == 30)
        let undo = try #require(countdown.undoableStart)
        #expect(undo.block == due.id)
        #expect(undo.start == Sample.start)
        #expect(undo.end == due.plannedStart.addingTimeInterval(TimeInterval(due.plannedMinutes) * 60))
    }

    @Test
    func `an Undo puts the block back planned and due, with no entry, and it never starts by itself again`() throws {
        let container = try store()
        let due = try dueBlock(container)
        let countdown = countdown(container, .atTheirTime)
        try #require(countdown.state == .working)

        #expect(countdown.undoPlanStart() == nil)

        #expect(countdown.state == .idle)
        #expect(due.state == .planned)
        #expect(due.plannedStart == Sample.start.addingTimeInterval(-600))
        #expect(due.plannedMinutes == 30)
        #expect(due.keptPlannedStart == nil)
        #expect(due.entries?.isEmpty ?? true)
        #expect(countdown.undoableStart == nil)
        #expect(countdown.plan?.offered === due)
        countdown.reschedule()
        #expect(countdown.state == .idle)
        #expect(countdown.undoPlanStart() == .expired)
        // A notification's Undo for a start that is no longer there undoes nothing.
        countdown.undoPlanStart(fromAlertOf: due.id)
        #expect(countdown.state == .idle)
    }

    @Test func `an Undo after a switch undoes nothing, and the panel no longer offers it`() throws {
        let container = try store()
        let due = try dueBlock(container)
        let countdown = countdown(container, .atTheirTime)
        let globex = try #require(countdown.workspaces.first { $0.name == "Globex" })
        countdown.start(globex)

        #expect(countdown.undoableStart == nil)
        #expect(countdown.undoPlanStart() == .notRunning)
        #expect(try running(container)?.workspace === globex)
        #expect(due.state == .done)
        countdown.undoPlanStart(fromAlertOf: UUID())
        #expect(try running(container)?.workspace === globex)
    }

    @Test func `an end by hand while a block is due keeps it from starting by itself, also after a relaunch`() throws {
        let container = try store()
        let due = try dueBlock(container)
        try withDefaults { defaults in
            let countdown = countdown(container, .ask, defaults: defaults)
            let globex = try #require(countdown.workspaces.first { $0.name == "Globex" })
            countdown.start(globex)
            countdown.planStarts.setting.value = .atTheirTime
            #expect(try running(container)?.workspace === globex)

            countdown.endBlock()

            #expect(countdown.state == .idle)
            #expect(due.state == .planned)
            countdown.reschedule()
            #expect(countdown.state == .idle)
            let skipped = defaults.dictionary(forKey: PlanStarts.skippedKey)
            #expect(skipped?[due.id.uuidString] as? Date == Sample.start.addingTimeInterval(20 * 60))

            let relaunched = self.countdown(container, .atTheirTime, defaults: defaults, at: Sample.start + 60)
            #expect(relaunched.state == .idle)
            #expect(relaunched.plan?.offered === due)
        }
        // Without the defaults, as with the sample data, nothing is kept, so a relaunch starts it.
        #expect(countdown(container, .atTheirTime, at: Sample.start + 120).state == .working)
    }

    @Test(arguments: [AutoStart.Setting.ask, .whenBlockEnds])
    func `a block that ran out while the app was quit counts as a run-out at launch, which starts the due one`(
        setting: AutoStart.Setting,
    ) throws {
        let container = try store()
        let due = try dueBlock(container)
        let globex = try #require(countdown(container, .ask).workspaces.first { $0.name == "Globex" })
        try TimerEngine(context: container.mainContext).start(globex, minutes: 5, at: Sample.start - 15 * 60)

        let countdown = countdown(container, setting)

        if setting == .ask {
            #expect(countdown.state == .idle)
        } else {
            #expect(countdown.state == .working)
            #expect(try running(container) === due)
            // The launch is the return, and the 10 minutes since Globex's end are no long pause.
            #expect(due.plannedStart == Sample.start)
            #expect(due.plannedMinutes == 30)
        }
    }

    @Test func `an Undo drops a question about time away inside the block, and keeps one from before it`() throws {
        let inside = try store()
        let countdown = countdown(inside, .atTheirTime, timeAway: TimeAway(start: Sample.start, end: Sample.start))
        try #require(countdown.state == .working)
        countdown.undoPlanStart()
        #expect(countdown.away?.timeAway == nil)

        let before = try store()
        let earlier = TimeAway(start: Sample.start - 20 * 60, end: Sample.start)
        let other = self.countdown(before, .atTheirTime, timeAway: earlier)
        try #require(other.state == .working)
        other.undoPlanStart()
        #expect(other.state == .idle)
        #expect(other.away?.timeAway == earlier)
    }

    @Test func `an undone block stays skipped until its planned end, not its started end, across a relaunch`() throws {
        let container = try store()
        let due = try dueBlock(container)
        let globex = try #require(countdown(container, .ask).workspaces.first { $0.name == "Globex" })
        // Globex ran out 10 minutes ago, so the due block starts at full length, 10 minutes past its plan.
        try TimerEngine(context: container.mainContext).start(globex, minutes: 5, at: Sample.start - 15 * 60)
        try withDefaults { defaults in
            let countdown = countdown(container, .whenBlockEnds, defaults: defaults)
            try #require(countdown.undoableStart?.end == Sample.start + 30 * 60)

            #expect(countdown.undoPlanStart() == nil)

            let skipped = defaults.dictionary(forKey: PlanStarts.skippedKey)
            #expect(skipped?[due.id.uuidString] as? Date == Sample.start + 20 * 60)
            let relaunched = self.countdown(container, .atTheirTime, defaults: defaults, at: Sample.start + 60)
            #expect(relaunched.state == .idle)
            #expect(relaunched.plan?.offered === due)
        }
    }

    @Test func `switching the setting to At their time while a block is due starts it at the change`() throws {
        let container = try store()
        let due = try dueBlock(container)
        let countdown = countdown(container, .ask)
        try #require(countdown.state == .idle)

        countdown.planStarts.setting.value = .atTheirTime

        #expect(countdown.state == .working)
        #expect(try running(container) === due)
        #expect(due.plannedStart == Sample.start)
    }

    @Test func `with no plan the setting does nothing`() throws {
        let container = try store(.empty)
        let countdown = countdown(container, .atTheirTime)

        #expect(countdown.state == .idle)
        #expect(countdown.plan?.offered == nil)
        #expect(countdown.undoableStart == nil)
    }
}
