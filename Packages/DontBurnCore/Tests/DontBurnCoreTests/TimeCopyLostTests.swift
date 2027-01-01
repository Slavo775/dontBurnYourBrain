@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: a copy whose add got no answer is looked for where it went. Once
// he chose otherwise, nothing more of it goes there.

private extension StandInTasksApp {
    /// How many entries each task of `project` has, of those made since the start.
    func made(in project: String) -> [Int] {
        change { state in state.tasks.dropFirst(5).filter { $0.project == project }.map(\.time.count) }
    }

    /// Has the next call of `operation` get no answer, once it took effect or not.
    func loses(_ operation: String, isMade: Bool) {
        change { $0.failures[operation] = (IssueTrackerError.noAnswer, isMade) }
    }
}

/// What gets no answer when a ticket's time goes to the open project for the
/// first time, and what is there of it before and after he chose another one.
struct LostCopy: Sendable {
    let call: String
    let isMade: Bool
    let before: [Int]
    let after: [Int]

    static let ofTicket = [
        LostCopy(call: "create", isMade: false, before: [], after: []),
        LostCopy(call: "create", isMade: true, before: [0], after: [0]),
        LostCopy(call: "logTime", isMade: false, before: [0], after: [0]),
        LostCopy(call: "logTime", isMade: true, before: [1], after: [0]),
    ]
    /// The task of meetings is made with its first entry.
    static let ofMeeting = [
        LostCopy(call: "logTime", isMade: false, before: [], after: []),
        LostCopy(call: "logTime", isMade: true, before: [1], after: [0]),
    ]
}

@MainActor
@Test(arguments: LostCopy.ofTicket.map { ($0, false) } + LostCopy.ofMeeting.map { ($0, true) })
func `after a lost add nothing more goes to the project he left, and what got there is taken back`(
    lost: LostCopy, isMeeting: Bool,
) async throws {
    let desk = try CopyDesk()
    desk.app.change { $0.projects.append(StandInProject(slug: "mine", name: "Mine", isPrivate: true)) }
    try desk.entry(
        0, 30, on: isMeeting ? nil : SampleData.issues[0], kind: isMeeting ? .meeting : .work, note: "Not for others",
    )
    desk.app.loses(lost.call, isMade: lost.isMade)
    try await desk.desk.write()
    #expect(desk.app.made(in: "acme-web") == lost.before)

    try desk.roster.start(
        desk.webShop, in: "mine", isPrivate: true, of: desk.desk.account, at: nine, calendar: prague,
    )
    try await desk.desk.write()
    #expect(desk.app.made(in: "acme-web") == lost.after)
    #expect(desk.app.made(in: "mine") == [1])
    #expect(try desk.failure() == nil)
}

@MainActor
@Test(arguments: [false, true])
func `switched off, a project sends nothing after a lost add when another one's own tasks move`(
    isMade: Bool,
) async throws {
    let desk = try MoveDesk()
    let webShop = desk.desk.desk.webShop
    let roster = TimeCopyRoster(context: desk.desk.context)
    try roster.start(webShop, in: "acme-web", of: desk.desk.account, at: nine, calendar: prague)
    let entry = try insert(desk.desk.context, webShop.workspace, at(0), at(30), project: webShop)
    try entry.link(fitting: SampleData.issues[0])
    try desk.desk.context.save()
    desk.app.loses(isMade ? "logTime" : "create", isMade: isMade)
    try await desk.desk.write()
    let there = desk.app.made(in: "acme-web")
    #expect(there == (isMade ? [1] : []))
    try roster.stop(webShop)

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.made(in: "acme-web") == there)
    // What got there is known now, and of the rest nothing is kept.
    let copies = try desk.desk.context.fetch(FetchDescriptor<TimeCopy>()).map(\.isOutcomeUnknown)
    #expect(copies == (isMade ? [false] : []))
}

/// What a lost add of a meeting keeps as its title: the issue's, or its key
/// when it has none, and nothing for a meeting with no issue.
@MainActor
@Test(arguments: [
    (nil, ""), (typed413, "ACM-413"), (issue412, issue412.title),
] as [(DontBurnCore.Issue?, String)])
func `a lost add of a meeting keeps the title of its issue, never the meeting's`(
    issue: DontBurnCore.Issue?, title: String,
) async throws {
    let desk = try CopyDesk()
    // A meeting's note is its title in the calendar, unless he typed another.
    let meeting = "Planning with Globex"
    try desk.entry(0, 30, on: issue, kind: .meeting, note: meeting)
    desk.app.loses("logTime", isMade: false)
    try await desk.desk.write()

    let copies = try desk.desk.context.fetch(FetchDescriptor<TimeCopy>())
    #expect(copies.map(\.isOutcomeUnknown) == [true])
    #expect(copies.map(\.sentTitle) == [title])
    // The note goes as the comment, as he chose, and into nothing else that is kept.
    #expect(copies.map(\.sentComment) == [meeting])
    #expect(copies.allSatisfy { ![$0.topicKey, $0.issueKey, $0.scope, $0.sentLink ?? ""].contains(meeting) })
}

@MainActor
@Test func `an own task renamed after its lost first copy has its time there once`() async throws {
    let desk = try MoveDesk()
    let context = desk.desk.context
    try TimeCopyRoster(context: context).start(
        desk.project, in: "acme-web", of: desk.desk.account, at: nine, calendar: prague,
    )
    let task = try desk.add("Ask for the report", from: 200, minutes: 25)
    // After his time and the agents' on the ticket.
    let program = LosingTasksApp(desk.app, call: 3, of: "logTime")
    try await desk.desk.sender(through: program).write([nineDay], since: nineDay, calendar: prague) { at(600) }
    try OwnTaskRoster(context: context).edit(task, title: "Ask again for the report", reference: "", note: "")
    try desk.desk.entry(225, 230, on: task.issue)
    try await desk.desk.write()

    let reports = desk.app.change { state in state.tasks.filter { $0.title.contains("report") } }
    #expect(reports.map(\.title) == ["Ask for the report"])
    #expect(reports.first?.time.map(\.minutes) == [30])
    // Nothing is kept of what it was called.
    #expect(try context.fetch(FetchDescriptor<TimeCopy>()).allSatisfy { $0.sentTitle.isEmpty && $0.sentLink == nil })
}

@MainActor
@Test func `an old own task of the title keeps its own task there beside one whose time was copied`() async throws {
    let desk = try MoveDesk()
    desk.app.change { $0.projects.append(StandInProject(slug: "platform", name: "Platform")) }
    let context = desk.desk.context
    let roster = OwnTaskRoster(context: context)
    // Last week's, done before he switched the copies on. One of the same title, and one of the same ticket.
    let title = "Set up the staging database"
    for (name, reference, start) in [("Weekly import", "", -4000.0), ("Look at the retries", "GLX-101", -4100)] {
        let old = try roster.create(title: name, reference: reference, note: "Old.", in: desk.project)
        try desk.desk.entry(start, start + 30, on: old.issue)
        try roster.mark(old, as: .done)
    }
    try desk.add("Weekly import", note: "New.", from: 200, minutes: 25)
    try TimeCopyRoster(context: context).start(
        desk.project, in: "platform", of: desk.desk.account, at: nine, calendar: prague,
    )
    try await desk.desk.write()
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let tasks = desk.app.change { state in state.tasks.dropFirst(5).filter { $0.title != title } }
    let imports = tasks.filter { $0.title == "Weekly import" }
    let texts = imports.map { "\($0.status) \($0.brief) \($0.time.map(\.minutes))" }
    #expect(Set(texts) == ["doing New. [25]", "done Old. [30]"])
    let retries = tasks.filter { $0.links == ["GLX-101"] }
    #expect(Set(retries.map(\.status)) == ["doing", "done"])
    try desk.expectNothingWaits()
}
