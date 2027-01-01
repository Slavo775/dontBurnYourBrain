@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #275: which days time goes by itself for, and what the owner does
// while the Tasks app answers. Nine is ten o'clock in Prague, on 15 Jan.

/// The stand-in with an owner who does something, once, just before a call of `operation` is answered.
final class InterruptedTasksApp: TasksAppCalling {
    private let app: StandInTasksApp
    private let operation: String
    private let meanwhile: @MainActor @Sendable () throws -> Void
    @MainActor private var isDone = false

    init(
        _ app: StandInTasksApp, before operation: String,
        meanwhile: @escaping @MainActor @Sendable () throws -> Void,
    ) {
        self.app = app
        self.operation = operation
        self.meanwhile = meanwhile
    }

    func answer(to call: Data) async throws -> Data {
        if try JSONDecoder().decode(StandInCall.self, from: call).operation == operation {
            try await interrupt()
        }
        return try await app.answer(to: call)
    }

    @MainActor
    private func interrupt() throws {
        guard !isDone else { return }
        isDone = true
        try meanwhile()
    }
}

@MainActor
@Test(arguments: ["get", "logTime"])
func `an entry he deletes while the app answers is no trouble, and the next moment sets it right`(
    operation: String,
) async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    let program = InterruptedTasksApp(desk.app, before: operation) { [context = desk.context] in
        try EntryEditor(context: context).delete(entry, at: at(600))
    }
    let sender = WorklogSender(context: desk.context, timeZone: prague.timeZone) { account in
        try TasksAppTracker(address: account.baseAddress, project: nil, program: program)
    }

    try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }
    // It was on its way already, or it was not.
    #expect(desk.app.hours("T-5") == (operation == "get" ? [] : ["h1 2026-01-15 10:00 30 owner"]))

    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)
    #expect(try desk.context.fetchCount(FetchDescriptor<WorklogPush>()) == 0)
}

@MainActor
@Test func `the account he removes while the app answers takes nothing down`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    let program = InterruptedTasksApp(desk.app, before: "get") { [context = desk.context, account = desk.account] in
        try TrackerAccountRoster(context: context, secrets: InMemorySecrets()).remove(account)
    }
    let sender = WorklogSender(context: desk.context, timeZone: prague.timeZone) { account in
        try TasksAppTracker(address: account.baseAddress, project: nil, program: program)
    }

    try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }

    #expect(desk.app.hours("T-5").isEmpty)
    #expect(sender.work == nil)
}

// MARK: - Which days

@Test func `it looks two weeks back, never before the switch, and at a day that changed however long ago`() {
    let now = local(12, 20, 14)
    func days(since: Date, changed: Set<Date> = []) -> [Date] {
        TimeReview.daysToWrite(since: since, changed: changed, now: now, calendar: prague)
    }

    #expect(days(since: local(12, 18)) == [local(12, 20), local(12, 19), local(12, 18)])
    #expect(days(since: local(3, 1)).count == 14)
    #expect(days(since: local(3, 1)).last == local(12, 7))
    // An entry of October corrected now, one of February from before the switch, and one tomorrow.
    let changed: Set = [local(10, 5, 9), local(2, 5), local(12, 21)]
    #expect(days(since: local(3, 1), changed: changed).last == local(10, 5))
    #expect(days(since: local(3, 1), changed: changed).count == 15)
}

@Test func `a save tells the days whose rows it may change, or that it changes none`() throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(810, 885)
    let running = try desk.entry(1500, 1501, on: nil)
    running.end = nil
    let days = { (models: [any PersistentModel]) in
        TimeReview.days(changedBy: models, now: at(1560), calendar: prague)
    }
    let nextDay = nineDay.addingTimeInterval(24 * 60 * 60)

    #expect(days([entry]) == [nineDay, nextDay])
    #expect(try days([#require(entry.issueLink)]) == [nineDay, nextDay])
    #expect(days([running]) == [nextDay])
    #expect(try days([desk.accept(30)]) == [nineDay])
    #expect(days([ReviewChange(day: nineDay, projectID: UUID(), issueKey: nil)]) == [nineDay])
    // Any day's rows may change with these.
    #expect(days([desk.project]) == [])
    #expect(days([desk.account]) == [])
    // What was sent is the app's own note, and a workspace has no part in it.
    #expect(days([]) == nil)
    let push = WorklogPush(day: nineDay, projectID: UUID(), issueKey: "T-5", trackerAccountID: UUID())
    #expect(try days([push, #require(desk.project.workspace)]) == nil)
}
