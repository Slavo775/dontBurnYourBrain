import DontBurnCore
import Foundation
import SwiftData
import Testing

/// The day off the countdown reads, which the menu bar, the panel and
/// Today's bands follow. Today's "Work anyway" marks through the countdown,
/// whose refresh must show the change at a fixed time too, which redraws
/// nothing by itself.
@MainActor
struct CountdownDayOffTests {
    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let countdown: Countdown
    private let planner: TimeOffPlanner

    /// A countdown frozen at the sample's time over the sample data, with
    /// nothing running and no calendars, so only days off by hand count.
    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        countdown = Countdown(container: container, fixedTime: Sample.start)
        planner = TimeOffPlanner(context: container.mainContext)
        try #require(countdown.state == .idle)
        try #require(!countdown.dayOff.isQuiet)
    }

    /// Marks each of today's marks of `workspace`, or of every workspace
    /// with `nil`, worked anyway, as Today's "Work anyway" does, then refreshes.
    private func workAnyway(_ workspace: Workspace?) throws {
        for mark in countdown.dayOff.marksWorkedAnyway(for: workspace?.id) {
            try planner.markWorkedAnyway(mark)
        }
        countdown.reschedule()
    }

    @Test func `at a fixed time, a workspace worked anyway is off no longer once the countdown refreshes`() throws {
        let globex = try #require(countdown.workspaces.first { $0.name == "Globex" })
        try planner.takeDayOff(Sample.start, in: .current, for: globex)
        countdown.reschedule()
        // Today's bands read the countdown's day off only when it was read at their moment.
        #expect(countdown.dayOff.now == Sample.start)
        #expect(countdown.dayOff.off(globex.id) == .allDay)
        #expect(countdown.dayOff.bands(of: countdown.workspaces).count == 1)

        try workAnyway(globex)

        #expect(countdown.dayOff.now == Sample.start)
        #expect(countdown.dayOff.off(globex.id) == nil)
        #expect(countdown.dayOff.bands(of: countdown.workspaces).isEmpty)
        #expect(countdown.dayOff.hasDayOffByHand(for: globex.id))
        #expect(countdown.state == .idle)
    }

    @Test func `a day off for every workspace is quiet until worked anyway, and starts nothing`() throws {
        try planner.takeDayOff(Sample.start, in: .current, for: nil)
        countdown.reschedule()
        #expect(countdown.dayOff.isQuiet)
        #expect(countdown.label == .dayOff)

        try workAnyway(nil)

        #expect(!countdown.dayOff.isQuiet)
        #expect(countdown.label != .dayOff)
        #expect(countdown.workspaces.allSatisfy { countdown.dayOff.off($0.id) == nil })
        #expect(countdown.state == .idle)
    }
}
