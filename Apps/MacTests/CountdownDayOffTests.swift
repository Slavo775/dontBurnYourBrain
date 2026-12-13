import DontBurnCore
import Foundation
import SwiftData
import Testing

/// The day off the countdown reads, which the menu bar, the panel and
/// Today's bands follow, changed through the countdown's own methods, as
/// the panel, the command bar and Today's "Work anyway" change it. Each
/// change must show at once at a fixed time too, which redraws nothing by
/// itself, so no test refreshes the countdown by hand.
@MainActor
struct CountdownDayOffTests {
    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let countdown: Countdown

    /// A countdown frozen at the sample's time over the sample data, with
    /// nothing running and no calendars, so only days off by hand count.
    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        countdown = Countdown(container: container, fixedTime: Sample.start)
        try #require(countdown.state == .idle)
        try #require(!countdown.dayOff.isQuiet)
    }

    /// Every stored time off. The sample data has none.
    private var records: [TimeOff] {
        get throws {
            try container.mainContext.fetch(FetchDescriptor<TimeOff>())
        }
    }

    private func sampleWorkspace(_ name: String) throws -> Workspace {
        try #require(countdown.workspaces.first { $0.name == name })
    }

    @Test(arguments: ["Globex", nil] as [String?])
    func `a day off is the day that holds the countdown's moment in the current calendar, for one workspace or all`(
        name: String?,
    ) throws {
        let workspace = try name.map(sampleWorkspace)
        let day = try #require(Calendar.current.dateInterval(of: .day, for: Sample.start))

        #expect(countdown.takeDayOff(for: workspace))

        let stored = try records
        #expect(stored.count == 1)
        let record = try #require(stored.first)
        #expect(record.workspaceID == workspace?.id)
        #expect(record.start == day.start)
        #expect(record.end == day.end)
        #expect(record.source == .manual)
    }

    @Test func `a workspace's day off shows at once, and worked anyway is not off but can be taken back`() throws {
        let globex = try sampleWorkspace("Globex")
        try #require(countdown.takeDayOff(for: globex))
        // Today's bands read the countdown's day off only when it was read at their moment.
        #expect(countdown.dayOff.now == Sample.start)
        #expect(countdown.dayOff.off(globex.id) == .allDay)
        #expect(countdown.dayOff.bands(of: countdown.workspaces).count == 1)

        countdown.markWorkedAnyway(countdown.dayOff.marksWorkedAnyway(for: globex.id))

        #expect(countdown.dayOff.now == Sample.start)
        #expect(countdown.dayOff.off(globex.id) == nil)
        #expect(countdown.dayOff.bands(of: countdown.workspaces).isEmpty)
        #expect(countdown.dayOff.hasDayOffByHand(for: globex.id))
        #expect(countdown.state == .idle)
    }

    @Test func `a day off for every workspace is quiet at once until worked anyway, and starts nothing`() throws {
        try #require(countdown.takeDayOff(for: nil))
        #expect(countdown.dayOff.isQuiet)
        #expect(countdown.label == .dayOff)

        countdown.markWorkedAnyway(countdown.dayOff.marksWorkedAnyway(for: nil))

        #expect(!countdown.dayOff.isQuiet)
        #expect(countdown.label != .dayOff)
        #expect(countdown.workspaces.allSatisfy { countdown.dayOff.off($0.id) == nil })
        #expect(countdown.state == .idle)
    }

    @Test func `taking back a day off removes it and shows at once, and taking back none is fine`() throws {
        let globex = try sampleWorkspace("Globex")
        #expect(countdown.takeBackDayOff(for: globex))
        try #require(countdown.takeDayOff(for: globex))
        try #require(countdown.dayOff.off(globex.id) == .allDay)

        #expect(countdown.takeBackDayOff(for: globex))

        #expect(try records.isEmpty)
        #expect(countdown.dayOff.off(globex.id) == nil)
        #expect(!countdown.dayOff.hasDayOffByHand(for: globex.id))
    }

    @Test func `a mark read before its day off was taken back marks nothing, but the countdown refreshes`() throws {
        let globex = try sampleWorkspace("Globex")
        try #require(countdown.takeDayOff(for: globex))
        let marks = countdown.dayOff.marksWorkedAnyway(for: globex.id)
        try #require(marks.count == 1)
        // Taken back past the countdown, so it still shows the day off and its mark.
        try TimeOffPlanner(context: container.mainContext).takeBackDayOff(Sample.start, in: .current, for: globex)
        try #require(countdown.dayOff.off(globex.id) == .allDay)

        countdown.markWorkedAnyway(marks)

        #expect(try records.isEmpty)
        #expect(countdown.dayOff.off(globex.id) == nil)
        #expect(!countdown.dayOff.hasDayOffByHand(for: globex.id))
    }

    @Test func `without a store, the countdown takes no day off and takes none back`() {
        let storeless = Countdown(container: nil, fixedTime: Sample.start)

        #expect(!storeless.takeDayOff(for: nil))
        #expect(!storeless.takeBackDayOff(for: nil))
        #expect(storeless.dayOff.timeOff == nil)
        #expect(!storeless.dayOff.isQuiet)
    }
}
