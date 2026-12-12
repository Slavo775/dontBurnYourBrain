import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #188: the menu bar item while a planned block is due with nothing
/// running, and a notification's Skip, as the countdown takes them, on the
/// sample data with the sample plan's due block, Acme from 10 minutes before
/// the sample's start for 30 minutes, frozen at the sample's start. A frozen
/// countdown gives no alerts, as without the notification permission, so
/// these also show that the menu bar needs neither.
@MainActor
struct CountdownDueTests {
    /// A store in memory with the sample data and `plan`.
    private func store(_ plan: SamplePlan = .due) throws -> ModelContainer {
        let container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        try plan.apply(to: container.mainContext, now: Sample.start)
        return container
    }

    /// A countdown on `container` frozen at the sample's start, with `setting`.
    private func countdown(_ container: ModelContainer, _ setting: AutoStart.Setting = .ask) -> Countdown {
        Countdown(
            container: container, fixedTime: Sample.start,
            planStarts: PlanStarts(setting: StartPlannedSetting(defaults: nil, launchValue: setting)),
        )
    }

    /// Whether the menu bar item shows a planned block as due.
    private func showsDue(_ countdown: Countdown) -> Bool {
        if case .due = countdown.label {
            true
        } else {
            false
        }
    }

    private func workspace(_ name: String, of countdown: Countdown) throws -> Workspace {
        try #require(countdown.workspaces.first { $0.name == name })
    }

    @Test func `with nothing running the due block shows in the menu bar in its workspace's name and color`() throws {
        let container = try store()
        let countdown = countdown(container)
        let acme = try workspace("Acme", of: countdown)

        #expect(countdown.label == .due(name: "Acme", color: acme.color))
        // Announced 10 minutes before the start, so reminded of at the start and 10 minutes after it,
        // and the countdown reads the plan again by then at the latest.
        let next = Sample.start.addingTimeInterval(600)
        #expect(countdown.plan?.nextReminder(timer: .idle, skipped: []) == next)
        #expect(try #require(countdown.nextPlanCheck(timer: .idle)) <= next)
    }

    @Test func `its Skip takes the block off the menu bar and stops its reminders, and it stays on the plan`() throws {
        let container = try store()
        let countdown = countdown(container)
        let due = try #require(countdown.plan?.plan.due)

        countdown.skip(fromAlertOf: due.id)

        #expect(!showsDue(countdown))
        #expect(countdown.planStarts.rule.skipped == [due.id])
        #expect(countdown.plan?.nextReminder(timer: .idle, skipped: countdown.planStarts.rule.skipped) == nil)
        #expect(countdown.state == .idle)
        #expect(due.state == .planned)
        #expect(countdown.plan?.offered === due)
    }

    @Test func `a Skip of a block no longer planned changes nothing`() throws {
        let container = try store()
        let countdown = countdown(container)
        let due = try #require(countdown.plan?.plan.due)

        countdown.skip(fromAlertOf: UUID())
        #expect(countdown.planStarts.rule.skipped.isEmpty)
        #expect(showsDue(countdown))

        let id = due.id
        try DayPlanner(context: container.mainContext).remove(due)
        countdown.skip(fromAlertOf: id)
        #expect(countdown.planStarts.rule.skipped.isEmpty)
        #expect(!showsDue(countdown))
    }

    @Test func `with no plan the menu bar shows what it showed before`() throws {
        let container = try store(.empty)
        let countdown = countdown(container)

        guard case .idle = countdown.label else {
            Issue.record("Expected nothing running, got \(countdown.label)")
            return
        }
        #expect(countdown.plan?.remindedBlock(timer: .idle, skipped: []) == nil)
    }

    @Test func `a block started from its notification, or another running, is shown running, never due`() throws {
        let container = try store()
        let countdown = countdown(container)
        let due = try #require(countdown.plan?.plan.due)
        let globex = try workspace("Globex", of: countdown)

        countdown.start(globex)
        guard case .running(name: "Globex", _, _) = countdown.label else {
            Issue.record("Expected Globex running, got \(countdown.label)")
            return
        }

        countdown.start(fromAlertOf: due.id)
        guard case .running(name: "Acme", _, _) = countdown.label else {
            Issue.record("Expected Acme running, got \(countdown.label)")
            return
        }
    }

    @Test func `a block due when he ends another by hand is not shown as due afterwards`() throws {
        let container = try store()
        let countdown = countdown(container)
        let due = try #require(countdown.plan?.plan.due)

        try countdown.start(workspace("Globex", of: countdown))
        countdown.endBlock()

        #expect(countdown.state == .idle)
        #expect(countdown.planStarts.rule.skipped.contains(due.id))
        #expect(!showsDue(countdown))
        #expect(countdown.plan?.offered === due)
    }

    @Test func `at their time the due block starts, so it is shown running, and after Undo never as due`() throws {
        let container = try store()
        let countdown = countdown(container, .atTheirTime)
        let due = try #require(countdown.planStarts.undo?.block)

        guard case .running(name: "Acme", _, _) = countdown.label else {
            Issue.record("Expected Acme running, got \(countdown.label)")
            return
        }

        #expect(countdown.undoPlanStart() == nil)
        #expect(countdown.state == .idle)
        #expect(countdown.plan?.plan.due?.id == due)
        #expect(!showsDue(countdown))
    }

    @Test(arguments: ["Acme", nil] as [String?])
    func `a day off for the block's workspace, or for every one, takes it off the menu bar`(name: String?) throws {
        let container = try store()
        let countdown = countdown(container)
        let workspace = try name.map { try workspace($0, of: countdown) }

        #expect(countdown.takeDayOff(for: workspace))

        #expect(!showsDue(countdown))
        #expect(countdown.plan?.nextReminder(timer: .idle, skipped: []) == nil)
    }
}
