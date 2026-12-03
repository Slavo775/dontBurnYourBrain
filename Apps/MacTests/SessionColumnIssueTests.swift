import DontBurnCore
import Foundation
import Testing

private let checkout = DontBurnCore.Issue(
    trackerKind: .jira, key: "ACM-412", title: "Tracker's title", webAddress: URL(string: "https://acme.example/412"),
)

/// When the session column asks the tracker about a session's issue, what it
/// takes from the answer, and what the issue picker does to the session.
/// Nothing reaches a real tracker. The time limit stops a run whose lookup
/// never comes, instead of waiting for ever.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SessionColumnIssueTests {
    @Test func `nothing is asked while the column is hidden, and once when it shows`() async throws {
        let desk = try IssueDesk(tracker: LookUpTracker(found: [checkout]))
        defer { desk.remove() }

        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-412")
        await settle()
        #expect(desk.tracker.asked.isEmpty)
        #expect(desk.current(Sample.acme)?.title == "Agent's title")

        desk.column.isShown = true
        await waitUntil { desk.current(Sample.acme)?.title == "Tracker's title" }
        #expect(desk.tracker.asked == ["ACM-412"])
        #expect(desk.current(Sample.acme)?.origin == .agent)

        desk.column.isShown = false
        desk.column.isShown = true
        await settle()
        #expect(desk.tracker.asked == ["ACM-412"])
    }

    @Test func `while shown, each report and each choice is asked about once, and other events ask nothing`(
    ) async throws {
        let desk = try IssueDesk(tracker: LookUpTracker())
        defer { desk.remove() }
        desk.column.isShown = true

        try desk.start(Sample.acme)
        try desk.send("UserPromptSubmit", Sample.acme)
        await settle()
        #expect(desk.tracker.asked.isEmpty)

        try desk.report(Sample.acme, "ACM-412")
        await waitUntil { desk.tracker.ended == 1 }
        try desk.send("Stop", Sample.acme)
        await settle()
        #expect(desk.tracker.asked == ["ACM-412"])

        // The same key again: a tracker that failed before is asked again.
        try desk.report(Sample.acme, "ACM-412")
        await waitUntil { desk.tracker.ended == 2 }
        #expect(desk.tracker.asked == ["ACM-412", "ACM-412"])

        desk.column.openPicker(for: Sample.acme)
        desk.column.take(.use(DontBurnCore.Issue(trackerKind: nil, key: "ACM-415", title: "")))
        await waitUntil { desk.tracker.ended == 3 }
        await settle()
        #expect(desk.tracker.asked == ["ACM-412", "ACM-412", "ACM-415"])
    }

    @Test func `a lookup running when the column hides is cancelled, takes nothing, and is asked again`() async throws {
        let hold = Hold()
        let desk = try IssueDesk(tracker: LookUpTracker(found: [checkout], hold: hold))
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-412")
        await hold.entry()

        desk.column.isShown = false
        hold.release()
        await waitUntil { desk.tracker.ended == 1 }
        await settle()
        #expect(desk.tracker.cancelled == ["ACM-412"])
        #expect(desk.current(Sample.acme)?.title == "Agent's title")

        desk.column.isShown = true
        await waitUntil { desk.current(Sample.acme)?.title == "Tracker's title" }
        #expect(desk.tracker.asked == ["ACM-412", "ACM-412"])
        #expect(desk.tracker.cancelled == ["ACM-412"])
    }

    @Test func `a lookup that fails takes nothing, and a key the tracker does not know is marked`() async throws {
        let failing = try IssueDesk(tracker: LookUpTracker(failure: .unreachable))
        let empty = try IssueDesk(tracker: LookUpTracker())
        defer {
            failing.remove()
            empty.remove()
        }

        for desk in [failing, empty] {
            desk.column.isShown = true
            try desk.start(Sample.acme)
            try desk.report(Sample.acme, "ACM-999")
        }
        await waitUntil { empty.current(Sample.acme)?.isNotFound == true && failing.tracker.ended == 1 }
        await settle()

        #expect(failing.current(Sample.acme) == SessionIssue(key: "ACM-999", title: "Agent's title", origin: .agent))
        #expect(empty.current(Sample.acme)?.title == "Agent's title")
        #expect(empty.saved().sessions.first?.issues?.current?.isNotFound == true)
    }

    @Test func `a session whose project has no tracker, or that is in no project, is never asked about`() async throws {
        let desk = try IssueDesk(tracker: LookUpTracker())
        defer { desk.remove() }
        desk.column.isShown = true

        try desk.start(Sample.globex, in: "/code/acme-mobile")
        try desk.start(Sample.personal, in: "/code/scratch")
        try desk.report(Sample.globex, "ACM-413")
        try desk.report(Sample.personal, "ACM-500")
        desk.column.isShown = false
        desk.column.isShown = true
        await settle()

        #expect(desk.tracker.asked.isEmpty)
        #expect(desk.current(Sample.globex)?.key == "ACM-413")
        desk.column.openPicker(for: Sample.globex)
        #expect(desk.column.picker?.tracker == nil)
        #expect(desk.column.picker?.title == "Mobile app")
    }

    // MARK: - The picker

    @Test func `the picker lists the row's issues and its project's tracker, and a choice is the owner's, saved`(
    ) async throws {
        let desk = try IssueDesk(tracker: LookUpTracker(found: [checkout]))
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-398")
        try desk.report(Sample.acme, "ACM-412")
        await waitUntil { desk.current(Sample.acme)?.title == "Tracker's title" }

        desk.column.openPicker(for: Sample.acme)
        let picker = try #require(desk.column.picker)
        #expect(picker.title == "Web shop")
        #expect(picker.current?.key == "ACM-412")
        #expect(picker.earlier.map(\.key) == ["ACM-398"])
        #expect(picker.tracker?.kind == .jira)

        desk.column.take(.issue(DontBurnCore.Issue(trackerKind: .jira, key: "ACM-415", title: "Order history")))
        await waitUntil { desk.tracker.asked.count == 3 && desk.tracker.ended == 3 }
        await settle()

        #expect(desk.column.picker == nil)
        let saved = try #require(desk.saved().sessions.first?.issues)
        #expect(saved.current?.key == "ACM-415")
        #expect(saved.current?.title == "Order history")
        #expect(saved.current?.origin == .owner)
        // The tracker knows no ACM-415, which only marks it.
        #expect(saved.current?.isNotFound == true)
        #expect(saved.earlier.map(\.key) == ["ACM-412", "ACM-398"])
        #expect(desk.column.list.rows.first?.issue?.origin == .owner)
    }

    @Test func `taking the issue off closes the picker, and the row and the file keep it first among the earlier`(
    ) throws {
        let desk = try IssueDesk(tracker: LookUpTracker())
        defer { desk.remove() }
        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-412")
        desk.column.show(.all)
        desk.column.openPicker(for: Sample.acme)

        desk.column.take(.takeOff(key: "ACM-412"))

        #expect(desk.column.picker == nil)
        #expect(desk.column.list.rows.first?.issue == nil)
        #expect(desk.column.list.rows.first?.earlierIssues.map(\.key) == ["ACM-412"])
        #expect(desk.saved().sessions.first?.issues?.earlier.map(\.key) == ["ACM-412"])
        #expect(desk.tracker.asked.isEmpty)
    }

    @Test func `the picker closes when the column hides, and when its session goes`() throws {
        let desk = try IssueDesk(tracker: LookUpTracker())
        defer { desk.remove() }
        try desk.start(Sample.acme)
        try desk.start(Sample.globex)
        desk.column.isShown = true

        desk.column.openPicker(for: Sample.acme)
        #expect(desk.column.picker != nil)
        desk.column.isShown = false
        #expect(desk.column.picker == nil)

        desk.column.isShown = true
        desk.column.openPicker(for: Sample.globex)
        try desk.send("SessionEnd", Sample.globex)
        #expect(desk.column.picker == nil)
        #expect(desk.column.list.rows.map(\.id) == [Sample.acme])
    }

    @Test func `a picker for a session that is not listed does not open, and a line that does nothing is ignored`(
    ) throws {
        let desk = try IssueDesk(tracker: LookUpTracker())
        defer { desk.remove() }
        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-412")
        desk.column.show(.all)

        desk.column.openPicker(for: Sample.globex)
        #expect(desk.column.picker == nil)

        desk.column.openPicker(for: Sample.acme)
        for row in [IssuePicker.Row.heading(.current), .loading(.found), .failed(.assigned), .noMatch, .noIssues] {
            desk.column.take(row)
        }
        #expect(desk.column.picker != nil)
        #expect(desk.current(Sample.acme)?.key == "ACM-412")
    }
}
