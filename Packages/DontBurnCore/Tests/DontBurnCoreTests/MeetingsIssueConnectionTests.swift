@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #204: where a calendar's meetings go, as Settings keeps it and the
// new-month prompt adds to it, in a local store in memory. The calendars are
// the stand-ins of CalendarConnectionFixture.

/// A connection to the sample calendars with Acme team counted for Acme, in
/// `mode`, read once.
@MainActor
private func acmeTeamConnection(
    _ mode: MeetingsIssueMode, in context: ModelContext,
) async throws -> CalendarConnection {
    let calendars = allowedConnection(context)
    try await calendars.reload()
    try calendars.setCounted(true, calendarID: acmeTeam)
    try calendars.setWorkspace(acmeWorkspace, calendarID: acmeTeam)
    try calendars.setMeetingsMode(mode, calendarID: acmeTeam)
    return calendars
}

/// Every month Acme team keeps an issue for, as `month key`, in month order.
private func keptMonths(_ context: ModelContext) throws -> [String] {
    try context.fetch(FetchDescriptor<MeetingsMonth>(sortBy: [SortDescriptor(\.year), SortDescriptor(\.month)]))
        .map { "\($0.year)-\($0.month) \($0.issueKey)" }
}

/// What a log through the connection handed on: each issue, or `-` for none.
@MainActor
private final class Logged {
    var issues: [String] = []

    func log(_ issue: MeetingsIssue?) {
        issues.append(issue?.key ?? "-")
    }
}

// MARK: - Settings

@MainActor
@Test func `in One issue, Settings keeps the one issue, used for every month`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.oneIssue, in: context)
    let issue = meetingsIssue()

    try calendars.setMeetingsIssue(issue, calendarID: acmeTeam, at: local(12, 2, 10), calendar: prague)

    #expect(calendars.choices.meetingsMode(ofCalendar: acmeTeam) == .oneIssue)
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: november) == issue)
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == issue)
    #expect(try keptMonths(context) == [])
}

@MainActor
@Test func `in An issue per month, Settings keeps the issue of the month that holds now, and no other`(
) async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.perMonth, in: context)
    let issue = meetingsIssue("ACM-120")

    try calendars.setMeetingsIssue(issue, calendarID: acmeTeam, at: local(12, 2, 10), calendar: prague)

    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == issue)
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: november) == nil)
    #expect(try keptMonths(context) == ["2026-12 ACM-120"])
    #expect(calendars.choices.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .ask(
        MeetingsMonthPrompt(
            calendarID: acmeTeam, workspaceID: acmeWorkspace, month: november,
            nearest: MeetingsMonthPrompt.Nearest(month: december, issue: issue),
        ),
    ))
}

@MainActor
@Test func `a second pick for the same month changes its issue, and none takes the month's issue off`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.perMonth, in: context)
    let now = local(12, 2, 10)

    try calendars.setMeetingsIssue(meetingsIssue(), calendarID: acmeTeam, at: now, calendar: prague)
    try calendars.setMeetingsIssue(meetingsIssue("ACM-120"), calendarID: acmeTeam, at: now, calendar: prague)
    #expect(try keptMonths(context) == ["2026-12 ACM-120"])

    try calendars.setMeetingsIssue(nil, calendarID: acmeTeam, at: now, calendar: prague)
    #expect(try keptMonths(context) == [])
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == nil)
}

@MainActor
@Test func `in Ask each time, Settings keeps no issue`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.askEachTime, in: context)

    try calendars.setMeetingsIssue(meetingsIssue(), calendarID: acmeTeam, at: local(12, 2, 10), calendar: prague)

    let choice = try #require(try context.fetch(FetchDescriptor<CalendarChoice>()).first)
    #expect(choice.meetingsIssueKey == nil)
    #expect(try keptMonths(context) == [])
}

@MainActor
@Test func `switching modes keeps the one issue and the months for a switch back`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.oneIssue, in: context)
    let (one, ofDecember) = (meetingsIssue(), meetingsIssue("ACM-120"))
    let now = local(12, 2, 10)
    try calendars.setMeetingsIssue(one, calendarID: acmeTeam, at: now, calendar: prague)
    try calendars.setMeetingsMode(.perMonth, calendarID: acmeTeam)
    try calendars.setMeetingsIssue(ofDecember, calendarID: acmeTeam, at: now, calendar: prague)

    try calendars.setMeetingsMode(.askEachTime, calendarID: acmeTeam)
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == nil)
    try calendars.setMeetingsMode(.oneIssue, calendarID: acmeTeam)
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == one)
    try calendars.setMeetingsMode(.perMonth, calendarID: acmeTeam)
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == ofDecember)
}

@MainActor
@Test func `another workspace resets the meetings to Ask each time, and drops the issue and every month`(
) async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.oneIssue, in: context)
    try calendars.setMeetingsIssue(meetingsIssue(), calendarID: acmeTeam, at: local(11, 2), calendar: prague)
    try calendars.setMeetingsMode(.perMonth, calendarID: acmeTeam)
    for day in [local(11, 2), local(12, 2)] {
        try calendars.setMeetingsIssue(meetingsIssue("ACM-120"), calendarID: acmeTeam, at: day, calendar: prague)
    }
    // Another calendar's month stays.
    context.insert(MeetingsMonth(calendarID: globexProjects, month: december, issue: meetingsIssue("GLX-88")))
    try context.save()

    // The same workspace again changes nothing.
    try calendars.setWorkspace(acmeWorkspace, calendarID: acmeTeam)
    #expect(try keptMonths(context).count == 3)

    try calendars.setWorkspace(globexWorkspace, calendarID: acmeTeam)

    let choice = try #require(try context.fetch(FetchDescriptor<CalendarChoice>()).first { $0.calendarID == acmeTeam })
    #expect(choice.meetingsMode == .askEachTime)
    #expect(choice.meetingsProjectID == nil)
    #expect(choice.meetingsIssueKey == nil)
    #expect(try keptMonths(context) == ["2026-12 GLX-88"])
    #expect(calendars.choices.meetingsMode(ofCalendar: acmeTeam) == .askEachTime)
    #expect(calendars.choices.step(logging: novemberWeekly, in: globexWorkspace, calendar: prague) == .log(nil))
}

@MainActor
@Test func `the meetings issue survives a new reading of the store, as after a restart`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.perMonth, in: context)
    let issue = meetingsIssue("ACM-120")
    try calendars.setMeetingsIssue(issue, calendarID: acmeTeam, at: local(12, 2, 10), calendar: prague)

    let again = allowedConnection(context)
    try await again.reload()

    #expect(again.choices == calendars.choices)
    #expect(again.choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == issue)
}

// MARK: - Logging a meeting and the new-month prompt

@MainActor
@Test func `a log with the month's issue known logs at once and shows no prompt`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.perMonth, in: context)
    try calendars.setMeetingsIssue(meetingsIssue(), calendarID: acmeTeam, at: local(12, 2), calendar: prague)
    let logged = Logged()

    let prompt = calendars.log(decemberReview, in: acmeWorkspace, calendar: prague, by: logged.log)

    #expect(prompt == nil)
    #expect(logged.issues == ["ACM-100"])
}

@MainActor
@Test(arguments: [MeetingsIssueMode.askEachTime, .oneIssue])
func `a log in Ask each time, or in One issue with none chosen, logs at once with no issue`(
    mode: MeetingsIssueMode,
) async throws {
    let calendars = try await acmeTeamConnection(mode, in: localCalendarContext())
    let logged = Logged()

    #expect(calendars.log(decemberReview, in: acmeWorkspace, calendar: prague, by: logged.log) == nil)
    #expect(logged.issues == ["-"])
}

@MainActor
@Test func `the prompt logs nothing until a pick, and closing it keeps and logs nothing`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.perMonth, in: context)
    let logged = Logged()

    let prompt = calendars.log(novemberWeekly, in: acmeWorkspace, calendar: prague, by: logged.log)

    #expect(prompt?.month == november)
    #expect(prompt?.nearest == nil)
    #expect(logged.issues.isEmpty)
    #expect(try keptMonths(context) == [])
    // Closing calls nothing, so the next click asks again.
    #expect(calendars.log(novemberWeekly, in: acmeWorkspace, calendar: prague, by: logged.log) == prompt)
}

@MainActor
@Test func `one pick keeps the month's issue and logs the meeting, and the month's other meetings ask no more`(
) async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.perMonth, in: context)
    let logged = Logged()
    let prompt = try #require(calendars.log(novemberWeekly, in: acmeWorkspace, calendar: prague, by: logged.log))
    let ofNovember = meetingsIssue()

    try calendars.pick(ofNovember, on: prompt, then: logged.log)

    #expect(logged.issues == ["ACM-100"])
    #expect(try keptMonths(context) == ["2026-11 ACM-100"])
    let lateNovember = calendarEvent("Acme retro", local(11, 27, 14, 0), local(11, 27, 15, 0))
    #expect(calendars.log(lateNovember, in: acmeWorkspace, calendar: prague, by: logged.log) == nil)
    #expect(logged.issues == ["ACM-100", "ACM-100"])
    // December still asks, and names November.
    let next = calendars.log(decemberReview, in: acmeWorkspace, calendar: prague, by: logged.log)
    #expect(next == MeetingsMonthPrompt(
        calendarID: acmeTeam, workspaceID: acmeWorkspace, month: december,
        nearest: MeetingsMonthPrompt.Nearest(month: november, issue: ofNovember),
    ))
    #expect(logged.issues.count == 2)
}

@MainActor
@Test func `with no calendar access the choices are empty, so every meeting logs as today`() async throws {
    let context = try localCalendarContext()
    let calendars = try await acmeTeamConnection(.oneIssue, in: context)
    try calendars.setMeetingsIssue(meetingsIssue(), calendarID: acmeTeam, at: local(12, 2), calendar: prague)
    let refused = CalendarConnection(
        permission: FakeCalendarPermission(.refused), reader: CountingCalendarReader(), context: context,
    )
    try await refused.reload()
    let logged = Logged()

    #expect(refused.log(decemberReview, in: acmeWorkspace, calendar: prague, by: logged.log) == nil)
    #expect(logged.issues == ["-"])
}

// MARK: - A local store from 0.5.1

/// The local migration plan of v0.5.1, which knew versions 1 to 3.
private enum ReleasedLocalPlanV3: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LocalSchemaV1.self, LocalSchemaV2.self, LocalSchemaV3.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: LocalSchemaV1.self, toVersion: LocalSchemaV2.self),
            .lightweight(fromVersion: LocalSchemaV2.self, toVersion: LocalSchemaV3.self),
        ]
    }
}

@Test func `a local store of version 3 opens in version 4 with its choices and marks, its meetings asked each time`(
) throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)
        let webShop = UUID()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let schema = Schema(versionedSchema: LocalSchemaV3.self)
            let url = directory.appending(path: ModelStore.localFileName)
            let configuration = ModelConfiguration("Local", schema: schema, url: url, cloudKitDatabase: .none)
            let released = try ModelContext(
                ModelContainer(for: schema, migrationPlan: ReleasedLocalPlanV3.self, configurations: configuration),
            )
            released.insert(ProjectFolder(projectID: webShop, path: "~/code/acme-web"))
            released.insert(LocalSchemaV2.CalendarChoice(
                calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace,
            ))
            released.insert(LocalSchemaV2.CalendarChoice(
                calendarID: globexProjects, isCounted: false, workspaceID: nil,
            ))
            released.insert(SkippedMeeting(key: "sample-acme-weekly", isSeries: true))
            try released.save()
        }

        do {
            let local = try ModelContext(ModelStore.localOnDisk(in: directory))
            let choices = try local.fetch(FetchDescriptor<CalendarChoice>(sortBy: [SortDescriptor(\.calendarID)]))
            #expect(choices.map { "\($0.calendarID) \($0.isCounted) \($0.workspaceID?.uuidString ?? "-")" } == [
                "\(acmeTeam) true \(acmeWorkspace)", "\(globexProjects) false -",
            ])
            #expect(choices.map(\.meetingsMode) == [.askEachTime, .askEachTime])
            #expect(choices.allSatisfy { $0.meetingsProjectID == nil && $0.meetingsIssueKey == nil })
            #expect(try local.fetch(FetchDescriptor<SkippedMeeting>()).map { "\($0.key) \($0.isSeries)" } == [
                "sample-acme-weekly true",
            ])
            #expect(try local.fetchCount(FetchDescriptor<ProjectFolder>()) == 1)
            #expect(try local.fetchCount(FetchDescriptor<MeetingsMonth>()) == 0)
            #expect(CalendarChoices(choices).step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague)
                == .log(nil))
            local.insert(MeetingsMonth(calendarID: acmeTeam, month: november, issue: meetingsIssue(in: webShop)))
            try local.save()
        }

        let local = try ModelContext(ModelStore.localOnDisk(in: directory))
        #expect(try local.fetch(FetchDescriptor<MeetingsMonth>()).map { "\($0.year)-\($0.month) \($0.issueKey)" } == [
            "2026-11 ACM-100",
        ])
        #expect(try local.fetchCount(FetchDescriptor<CalendarChoice>()) == 2)
    }
}
