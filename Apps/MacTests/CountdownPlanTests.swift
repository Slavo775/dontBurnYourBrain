import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #134: a planned block's notification Start, as the countdown takes
/// it, on the sample data with the sample plan's due block, frozen at the
/// sample's start. A frozen countdown gives no alerts, so nothing is shown.
@MainActor
struct CountdownPlanTests {
    private let container: ModelContainer
    private let countdown: Countdown
    private let due: TimeBlock

    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        try SamplePlan.due.apply(to: container.mainContext, now: Sample.start)
        countdown = Countdown(container: container, fixedTime: Sample.start)
        due = try #require(countdown.plan?.plan.due)
        try #require(countdown.state == .idle)
    }

    private var running: TimeBlock? {
        get throws {
            try TimerEngine(context: container.mainContext).runningBlock()
        }
    }

    @Test func `the Start of a due block's notification starts it with its workspace, project and issue`() throws {
        #expect(countdown.plan?.offered === due)

        countdown.start(fromAlertOf: due.id)

        #expect(countdown.state == .working)
        #expect(!countdown.lastStepFailed)
        let block = try #require(try running)
        #expect(block === due)
        #expect(block.workspace?.name == "Acme")
        #expect(block.project?.name == "Web shop")
        #expect(block.issueLink?.key == "ACM-412")
        // Started, it is no longer offered.
        #expect(countdown.plan?.offered !== due)
    }

    @Test func `the Start reads the plan again, so a block removed since the last refresh starts nothing`() throws {
        let id = due.id
        try DayPlanner(context: container.mainContext).remove(due)
        #expect(countdown.state == .idle)

        countdown.start(fromAlertOf: id)

        #expect(countdown.state == .idle)
        #expect(try running == nil)
        countdown.start(fromAlertOf: UUID())
        #expect(countdown.state == .idle)
    }

    @Test func `the Start of a block whose workspace is off starts nothing, as only the app can start anyway`() throws {
        let acme = try #require(countdown.workspaces.first { $0.name == "Acme" })
        try TimeOffPlanner(context: container.mainContext).takeDayOff(Sample.start, in: .current, for: acme)
        countdown.reschedule()

        countdown.start(fromAlertOf: due.id)

        #expect(countdown.state == .idle)
        #expect(try running == nil)
    }

    @Test func `the Start of a due block ends the block that runs and starts the planned one`() throws {
        let globex = try #require(countdown.workspaces.first { $0.name == "Globex" })
        countdown.start(globex)
        let other = try #require(try running)
        #expect(other.workspace?.name == "Globex")

        countdown.start(fromAlertOf: due.id)

        #expect(try running === due)
        #expect(other.state != .running)
        #expect(countdown.state == .working)
    }
}
