@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #111: what sending leaves alone. Rows of another account or of a gone
// account never go out, and a cancelled send stops before its next step.

@MainActor
@Test func `rows of another account or of a gone account are never sent`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: SampleData.sentWorklogs)
    try desk.entry(0, 60, on: issue415)
    try desk.sentPush("ACM-415", id: "20001", minutes: 30).trackerAccountID = UUID()
    try desk.entry(60, 120, on: issue412)
    let other = TrackerAccount(kind: .jira, baseAddress: "https://acme-two.example", displayName: "Acme Jira 2")
    desk.context.insert(other)
    desk.webShop.trackerAccount = other
    try desk.context.save()

    #expect(try await desk.sendDay(through: tracker).isEmpty)
    #expect(tracker.calls.isEmpty)
}

@MainActor
@Test func `sending stops before the next step once cancelled, and keeps what went out`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    let sender = desk.sender(tracker)

    let task = Task { @MainActor in
        var sentFirst = false
        try await sender.send(steps) {
            // The first result's time is asked for after it arrived: cancel before the second step.
            if !sentFirst {
                sentFirst = true
                withUnsafeCurrentTask { $0?.cancel() }
            }
            return sentTime
        }
    }
    try await task.value

    #expect(tracker.calls("add") == ["add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])

    let none = Task { @MainActor in
        withUnsafeCurrentTask { $0?.cancel() }
        return try await desk.sender(tracker).prepare(desk.review())
    }
    #expect(try await none.value.isEmpty)
    #expect(tracker.calls("look up").count == 2)
}
