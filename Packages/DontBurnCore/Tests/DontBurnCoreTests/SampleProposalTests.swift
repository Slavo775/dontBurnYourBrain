@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #147's done-when list: with the sample sessions, which report ACM-412
// and ACM-413, Proposed shows the agent time, his own time and the total the
// card's table gives. ACM-413's project, Mobile app, has no tracker that
// keeps time, so ACM-413 is not proposed. Card #214: Web shop's time without
// an issue is proposed under its summary, and under none. Data platform keeps
// no such time, so its stretches are not. The sample set is seeded as the app
// seeds it, at the time the screenshots use.

/// Thursday 15 January 2026, 11:40 in Prague.
private let sampleNow = local(1, 15, 11, 40)

/// The sample set as the app seeds it at ``sampleNow``.
private func sampleContext() throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: sampleNow)
    try SampleData.seedHistory(into: context, now: sampleNow, calendar: prague)
    try SampleData.seedReview(into: context, now: sampleNow, calendar: prague)
    try SampleData.seedWorklogs(into: context, now: sampleNow, calendar: prague)
    return context
}

@Test(arguments: [SessionScenario.list, .many])
func `the sample sessions propose what the card's table says, Web shop's summaries too, and ACM-413 not at all`(
    scenario: SessionScenario,
) throws {
    let context = try sampleContext()
    let projects = try context.fetch(FetchDescriptor<Project>())
    let log = scenario.agentTime(projects: projects, now: sampleNow)

    let proposed = try ProposedTime(
        log: log, ownMinutes: 15, in: context, now: sampleNow, calendar: prague, keepsTime: sampleKeepsTime,
    )

    #expect(proposalLines(proposed) == [
        "15 Web shop ACM-412 65+15=75 block 50",
        "15 Web shop ACM-436 18+15=30 cut",
        "15 Web shop summary:fix the checkout redirect loop 35+15=45",
        "15 Web shop summary: 20+15=30",
        "14 Web shop ACM-415 100+15=120",
    ])
    // ACM-412 is two sessions at once, each counted.
    #expect(Set(log.stretches.filter { $0.issueKey == "ACM-412" }.map(\.sessionID)).count == 2)
    // ACM-413 was worked on, in a project whose tracker keeps no time.
    let mobileApp = try #require(projects.first { $0.name == "Mobile app" })
    #expect(log.stretches.contains { $0.issueKey == "ACM-413" && $0.projectID == mobileApp.id })
    #expect(try ProposedTime.isOffered(
        log: log, in: context, now: sampleNow, calendar: prague, keepsTime: sampleKeepsTime,
    ))
}

@Test(arguments: [SessionScenario.empty, .noHook])
func `without the sample sessions there is no agent time, and Proposed does not show`(
    scenario: SessionScenario,
) throws {
    let context = try sampleContext()
    let log = try scenario.agentTime(projects: context.fetch(FetchDescriptor<Project>()), now: sampleNow)

    #expect(log == AgentTimeLog())
    #expect(try !ProposedTime.isOffered(
        log: log, in: context, now: sampleNow, calendar: prague, keepsTime: sampleKeepsTime,
    ))
}

@Test func `without the sample projects the sample sessions bring no agent time`() {
    #expect(SessionScenario.list.agentTime(projects: [], now: sampleNow) == AgentTimeLog())
}
