import DontBurnCore
import Foundation
import Testing

/// How often the session column asks for a project's tracker, whose making
/// reads its sign-in from the Keychain: a tracker that could not be made is
/// asked for again only when the owner opens a picker, and one that works is
/// made once. Nothing reaches a real tracker or the Keychain.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SessionColumnTrackerTests {
    @Test func `a tracker that cannot be made is asked for once per account, whatever the sessions do`() throws {
        let tracker = LookUpTracker()
        let maker = TrackerMaker(fails: true, adapter: tracker)
        let desk = try IssueDesk(tracker: tracker, maker: maker)
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.start(Sample.globex)

        try desk.report(Sample.acme, "ACM-412")
        try desk.report(Sample.globex, "ACM-415")
        for name in ["Stop", "PostToolUse", "UserPromptSubmit"] {
            try desk.send(name, Sample.acme)
            try desk.send(name, Sample.globex)
        }
        try desk.report(Sample.acme, "ACM-412")
        try desk.report(Sample.acme, "ACM-398")
        for _ in 0 ..< 3 {
            desk.column.isShown = false
            desk.column.isShown = true
            desk.column.show(.all)
        }

        // Nothing more can come: the column asks the maker on the main actor
        // as each of these happens, and the maker gives it no tracker to ask.
        #expect(maker.calls == ["Acme Jira ACM"])
        #expect(desk.tracker.asked.isEmpty)
        #expect(desk.current(Sample.acme)?.key == "ACM-398")
        #expect(desk.current(Sample.acme)?.isNotFound == false)
    }

    @Test func `each picker opening asks for the tracker again, and one that works then serves the lookups`(
    ) async throws {
        let tracker = LookUpTracker()
        let maker = TrackerMaker(fails: true, adapter: tracker)
        let desk = try IssueDesk(tracker: tracker, maker: maker)
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-412")
        #expect(maker.calls.count == 1)

        desk.column.openPicker(for: Sample.acme)
        #expect(maker.calls.count == 2)
        #expect(desk.column.picker?.error(of: .assigned) != nil)
        desk.column.closePicker()
        try desk.report(Sample.acme, "ACM-415")
        #expect(maker.calls.count == 2)

        maker.fails = false
        desk.column.openPicker(for: Sample.acme)
        #expect(maker.calls.count == 3)
        desk.column.take(.use(DontBurnCore.Issue(trackerKind: nil, key: "ACM-500", title: "")))
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }
        try desk.report(Sample.acme, "ACM-398")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }

        #expect(maker.calls == Array(repeating: "Acme Jira ACM", count: 3))
        #expect(desk.tracker.asked == ["ACM-500", "ACM-398"])
    }

    @Test func `a picker opening that fails marks the account again, while the scope that works keeps its tracker`(
    ) async throws {
        let tracker = LookUpTracker()
        let maker = TrackerMaker(fails: false, adapter: tracker)
        let desk = try IssueDesk(tracker: tracker, maker: maker, mobileScope: "MOB")
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.start(Sample.globex, in: "/code/acme-mobile")
        try desk.report(Sample.acme, "ACM-412")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }

        maker.fails = true
        desk.column.openPicker(for: Sample.acme)
        desk.column.closePicker()
        try desk.report(Sample.acme, "ACM-415")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }
        try desk.report(Sample.globex, "ACM-413")

        #expect(maker.calls == ["Acme Jira ACM", "Acme Jira ACM"])
        #expect(desk.tracker.asked == ["ACM-412", "ACM-415"])
        // A later lookup in the scope that works, taken: one for ACM-413 would have been asked before it.
        try desk.report(Sample.acme, "ACM-398")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }
        #expect(desk.tracker.asked == ["ACM-412", "ACM-415", "ACM-398"])
    }

    @Test func `after one scope of an account fails, a lookup in another scope of it asks for nothing`() throws {
        let tracker = LookUpTracker()
        let maker = TrackerMaker(fails: true, adapter: tracker)
        let desk = try IssueDesk(tracker: tracker, maker: maker, mobileScope: "MOB")
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.start(Sample.globex, in: "/code/acme-mobile")

        try desk.report(Sample.acme, "ACM-412")
        try desk.report(Sample.globex, "ACM-413")
        desk.column.isShown = false
        desk.column.isShown = true

        // Nothing more can come: the column asks the maker on the main actor
        // as each of these happens, and the maker gives it no tracker to ask.
        #expect(maker.calls == ["Acme Jira ACM"])
        desk.column.openPicker(for: Sample.globex)
        #expect(maker.calls == ["Acme Jira ACM", "Acme Jira MOB"])
    }

    @Test func `a tracker that works is made once per account and scope, and serves lookups after hide and show`(
    ) async throws {
        let (first, second) = (Hold(), Hold())
        let tracker = LookUpTracker(holds: [first, second])
        let maker = TrackerMaker(fails: false, adapter: tracker)
        let desk = try IssueDesk(tracker: tracker, maker: maker, mobileScope: "MOB")
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.start(Sample.globex)
        try desk.start(Sample.personal, in: "/code/acme-mobile")

        try desk.report(Sample.acme, "ACM-412")
        await first.entry()
        // Hidden while it runs: cancelled, and asked again when the column shows.
        desk.column.isShown = false
        first.release()
        await tracker.waitUntilEnded(1)
        desk.column.isShown = true
        // Held there: the cancelled lookup would have taken its answer by now.
        await second.entry()
        #expect(desk.current(Sample.acme)?.isNotFound == false)
        second.release()
        // The tracker knows none of these keys, so each answer that is taken marks its issue.
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }
        try desk.report(Sample.globex, "ACM-415")
        await desk.column.waitUntil { desk.current(Sample.globex)?.isNotFound == true }
        try desk.report(Sample.personal, "ACM-413")
        await desk.column.waitUntil { desk.current(Sample.personal)?.isNotFound == true }
        desk.column.isShown = false
        desk.column.isShown = true

        #expect(maker.calls == ["Acme Jira ACM", "Acme Jira MOB"])
        #expect(tracker.asked == ["ACM-412", "ACM-412", "ACM-415", "ACM-413"])
        #expect(tracker.cancelled == ["ACM-412"])
        // A later lookup, taken: one the showing started would have been asked before it.
        try desk.report(Sample.acme, "ACM-398")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }
        #expect(tracker.asked == ["ACM-412", "ACM-412", "ACM-415", "ACM-413", "ACM-398"])
    }

    @Test func `a report from another process asks the tracker nothing, and the key stays as asked`() async throws {
        let tracker = LookUpTracker()
        let maker = TrackerMaker(fails: false, adapter: tracker)
        let desk = try IssueDesk(tracker: tracker, maker: maker)
        defer { desk.remove() }
        desk.column.isShown = true
        try desk.start(Sample.acme)
        try desk.report(Sample.acme, "ACM-412")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }

        try desk.report(Sample.acme, "ACM-412", processID: getpid() + 1)
        try desk.report(Sample.acme, "ACM-415", processID: getpid() + 1)
        desk.column.isShown = false
        desk.column.isShown = true

        #expect(desk.tracker.asked == ["ACM-412"])
        #expect(desk.current(Sample.acme)?.key == "ACM-412")
        #expect(maker.calls.count == 1)
        // A later report from the session's own process, taken: a lookup those
        // reports or the showing started would have been asked before it.
        try desk.report(Sample.acme, "ACM-398")
        await desk.column.waitUntil { desk.current(Sample.acme)?.isNotFound == true }
        #expect(desk.tracker.asked == ["ACM-412", "ACM-398"])
    }
}
