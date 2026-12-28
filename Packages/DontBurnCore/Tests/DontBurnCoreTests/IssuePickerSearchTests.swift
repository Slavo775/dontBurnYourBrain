@testable import DontBurnCore
import Foundation
import Testing

// What the issue picker asks the tracker about typed text, and which text
// names an issue by its key. Keys are the sample ones and titles are invented.

private let sampleJira = SampleIssueTracker(others: SampleData.otherIssues)

// MARK: - Asking the tracker

@MainActor
@Test func `the tracker is asked once typing pauses, and what it finds shows in its own part`() async {
    let clock = SkippingClock()
    let tracker = CountingTracker(sampleJira)
    let picker = IssuePicker.webShop(earlier: [SampleData.otherIssues[0]], tracker: tracker, clock: clock)
    await picker.loadAssigned()

    picker.text = "pay"
    #expect(picker.lines.suffix(2) == ["#found", "loading found"])
    await picker.search()

    #expect(clock.sleeps == [IssuePicker.defaultSearchPause])
    #expect(IssuePicker.defaultSearchPause == .milliseconds(300))
    #expect(tracker.calls == ["myIssues", "search pay"])
    // The checkout issue is assigned and the timeout earlier, so each shows only there.
    #expect(picker.lines == ["#earlier", "ACM-436", "#assigned", "ACM-412", "#found", "ACM-441", "ACM-447"])
}

@MainActor
@Test(arguments: ["acm-441", "https://acme.example/browse/ACM-441"])
func `a key or an address is looked up, and the typed key's line takes what was found`(text: String) async {
    let tracker = CountingTracker(sampleJira)
    let picker = IssuePicker.webShop(tracker: tracker)

    picker.text = text
    await picker.search()

    #expect(tracker.calls == ["issue \(text)"])
    #expect(picker.rows.first == .use(SampleData.otherIssues[1]))
}

@MainActor
@Test func `a key the tracker finds shows once, as its line to use it, not again among what was found`() async {
    let picker = IssuePicker.webShop(current: SampleData.issues[0], tracker: sampleJira)
    await picker.loadAssigned()

    picker.text = "acm-441"
    await picker.search()

    #expect(picker.found != nil)
    #expect(picker.rows == [.use(SampleData.otherIssues[1])])
}

@MainActor
@Test func `a lookup that finds nothing leaves the typed key, and the tracker's part with nothing goes`() async {
    let picker = IssuePicker.webShop(tracker: SampleIssueTracker(capabilities: [.lookUp]))

    picker.text = "ACM-999"
    await picker.search()

    #expect(picker.rows == [.use(DontBurnCore.Issue(trackerKind: nil, key: "ACM-999", title: ""))])
}

@MainActor
@Test func `an answer for text that changed while the tracker was asked is dropped`() async {
    let probe = SearchProbe()
    let tracker = CountingTracker(sampleJira) { _ in probe.picker?.text = "refund" }
    let picker = IssuePicker.webShop(tracker: tracker)
    probe.picker = picker

    picker.text = "pay"
    await picker.search()

    #expect(tracker.calls == ["search pay"])
    #expect(picker.found == nil)
    #expect(picker.lines.suffix(2) == ["#found", "loading found"])
}

@MainActor
@Test func `an answer that comes after the search was cancelled is dropped`() async {
    // Cancels the search's own task while the tracker is asked.
    let tracker = CountingTracker(sampleJira) { _ in withUnsafeCurrentTask { $0?.cancel() } }
    let picker = IssuePicker.webShop(tracker: tracker)

    picker.text = "pay"
    await Task { await picker.search() }.value

    #expect(tracker.calls == ["search pay"])
    #expect(picker.found == nil)
}

@MainActor
@Test func `a search cancelled while typing pauses asks nothing`() async {
    let tracker = CountingTracker(sampleJira)
    let picker = IssuePicker(
        title: "Web shop", current: nil, earlier: [],
        tracker: IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success(tracker)),
        clock: ContinuousClock(), searchPause: .seconds(3600),
    )
    picker.text = "pay"

    let task = Task { await picker.search() }
    task.cancel()
    await task.value

    #expect(tracker.calls.isEmpty)
    #expect(picker.found == nil)
}

@MainActor
@Test func `a search that fails says why in the tracker's part`() async throws {
    let picker = IssuePicker.webShop(tracker: FailingTracker(error: IssueTrackerError.signInRefused))

    picker.text = "pay"
    await picker.search()

    #expect(picker.lines.suffix(2) == ["#found", "failed found"])
    #expect(try #require(picker.error(of: .found)) as? IssueTrackerError == .signInRefused)
}

@MainActor
@Test func `text the tracker cannot answer about asks nothing and has no part for it`() async {
    let noSearch = CountingTracker(SampleIssueTracker(capabilities: [.lookUp]))
    let noLookUp = CountingTracker(SampleIssueTracker(capabilities: [.search]))
    let words = IssuePicker.webShop(tracker: noSearch)
    let key = IssuePicker.webShop(tracker: noLookUp)

    words.text = "pay"
    key.text = "ACM-441"
    await words.search()
    await key.search()

    #expect(noSearch.calls.isEmpty)
    #expect(noLookUp.calls.isEmpty)
    #expect(words.rows == [.noMatch])
    #expect(key.lines == ["use ACM-441"])
    #expect(!words.canSearch)
    #expect(key.canSearch)
}

@MainActor
@Test func `the tracker's titles in what it finds are held to the agent's rule`() async {
    let tracker = SampleIssueTracker(issues: [], others: [acmeIssue(450, "Pay \u{2066}isolate\u{2069}")])
    let picker = IssuePicker.webShop(tracker: tracker)

    picker.text = "ACM-450"
    await picker.search()

    #expect(picker.rows.first == .use(acmeIssue(450, "")))
}

@MainActor
@Test(arguments: ["ACM-500", "https://acme.example/browse/ACM-500"])
func `a ticket or its address lists the task of the Tasks app made for it, whose title and key name neither`(
    text: String,
) async {
    let tracker = CountingTracker(OneAnswerTracker(answer: retries))
    let picker = IssuePicker(
        title: "Data platform", current: nil, earlier: [],
        tracker: IssuePicker.Tracker(name: "Tasks app", kind: .tasksApp, adapter: .success(tracker)),
        clock: SkippingClock(),
    )

    await picker.loadAssigned()
    picker.text = text
    await picker.search()

    #expect(tracker.calls == ["myIssues", "search \(text)"])
    #expect(picker.rows == [.heading(.found), .issue(retries)])
}

@MainActor
@Test func `a card's address lists the card, though neither its number nor its title is in it`() async {
    let card = DontBurnCore.Issue(trackerKind: .trello, key: "#31", title: "Book the venue")
    let address = "https://trello.com/c/aB3dE5fG"
    let tracker = CountingTracker(OneAnswerTracker(answer: card))
    let picker = IssuePicker(
        title: "Side project", current: nil, earlier: [],
        tracker: IssuePicker.Tracker(name: "Personal Trello", kind: .trello, adapter: .success(tracker)),
        clock: SkippingClock(),
    )

    await picker.loadAssigned()
    picker.text = address
    await picker.search()

    #expect(tracker.calls == ["myIssues", "issue \(address)"])
    #expect(picker.rows == [.heading(.found), .issue(card)])
}

@MainActor
@Test func `what is found and also earlier, assigned or current shows once, never again under found`() async {
    #expect(await foundLines(earlier: [retries]) == ["#earlier", "T-2"])
    #expect(await foundLines(mine: [retries]) == ["#assigned", "T-2"])
    #expect(await foundLines(earlier: [retries], mine: [retries]) == ["#earlier", "T-2"])
    #expect(await foundLines(current: retries) == ["no match"])
}

/// The picker's lines once the Tasks app found the task for "retries".
@MainActor
private func foundLines(
    current: DontBurnCore.Issue? = nil, earlier: [DontBurnCore.Issue] = [], mine: [DontBurnCore.Issue] = [],
) async -> [String] {
    let tracker = OneAnswerTracker(answer: retries, mine: mine)
    let picker = IssuePicker(
        title: "Data platform", current: current, earlier: earlier,
        tracker: IssuePicker.Tracker(name: "Tasks app", kind: .tasksApp, adapter: .success(tracker)),
        clock: SkippingClock(),
    )
    await picker.loadAssigned()
    picker.text = "retries"
    await picker.search()
    return picker.lines
}

/// A task of the Tasks app made for the ticket ACM-500, which its key and title do not say.
private let retries = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-2", title: "Checkout retries")

/// A tracker that finds `answer` for whatever it is asked.
private struct OneAnswerTracker: EmptyTracker {
    let capabilities: Set<TrackerCapability> = [.listMyIssues, .search, .lookUp]
    var answer: DontBurnCore.Issue
    var mine: [DontBurnCore.Issue] = []

    func myIssues() async throws -> [DontBurnCore.Issue] {
        mine
    }

    func search(_: String) async throws -> [DontBurnCore.Issue] {
        [answer]
    }

    func issue(for _: String) async throws -> DontBurnCore.Issue? {
        answer
    }
}

/// Holds the picker a tracker's search changes while it is asked.
@MainActor
private final class SearchProbe {
    var picker: IssuePicker?
}

// MARK: - Which text names an issue

@MainActor
@Test(arguments: [
    ("ACM-412", "ACM-412"), ("acm-412", "ACM-412"), ("  Acm-412\n", "ACM-412"), ("#31", "#31"), (" #7 ", "#7"),
    ("A_1-7", "A_1-7"), ("ACM-0", "ACM-0"),
])
func `a key is taken in capitals, and a card number as it is, with no address`(text: String, key: String) throws {
    let issue = try #require(IssuePicker.typedIssue(text))

    #expect(issue == DontBurnCore.Issue(trackerKind: nil, key: key, title: ""))
}

@MainActor
@Test(arguments: [
    ("https://acme.example/browse/ACM-412", "ACM-412"),
    ("https://acme.example/browse/acm-412?focusedCommentId=1", "ACM-412"),
    ("HTTPS://acme.example/jira/ACM-412/", "ACM-412"),
    ("https://globex.example/browse/GLX-88#comment", "GLX-88"),
])
func `an https address whose path holds a key names that key, and keeps the address`(
    text: String, key: String,
) throws {
    let issue = try #require(IssuePicker.typedIssue(text))

    #expect(issue.key == key)
    #expect(issue.title.isEmpty)
    #expect(issue.webAddress?.absoluteString == text)
}

@MainActor
@Test(arguments: [
    "", "   ", "ACM", "ACM-", "-412", "412", "ACM 412", "ACM-41a", "ACM-412x", "ACM--412", "1CM-412", "ÄCM-412",
    "#", "#a", "#-1", "# 31", "#31a", "#\u{0663}\u{0661}", "AC/M-1", "../..", "ACM-1/../x", "%2e%2e", "ACM-1%2F..",
    "Checkout redirect loops",
])
func `any other text names no issue, so the tracker searches for it`(text: String) {
    #expect(IssuePicker.typedIssue(text) == nil)
}

@MainActor
@Test(arguments: [
    "file:///code/acme-web/ACM-412", "javascript:alert(1)//ACM-412", "http://acme.example/browse/ACM-412",
    "https://dev\(atSign)acme.example/browse/ACM-412", "https://dev:secret\(atSign)acme.example/browse/ACM-412",
    "https:///browse/ACM-412", "https://acme.example/browse/", "https://acme.example/browse/Checkout",
    "ftp://acme.example/ACM-412", "acme.example/browse/ACM-412",
])
func `an address that is not https, has a user name, or holds no key names no issue`(text: String) {
    #expect(IssuePicker.typedIssue(text) == nil)
}

@MainActor
@Test func `a key longer than a report's, or text of 10,000 characters, names no issue`() {
    let longest = "A" + String(repeating: "B", count: IssueReport.maximumKeyLength - 3) + "-1"
    #expect(longest.count == IssueReport.maximumKeyLength)

    #expect(IssuePicker.typedIssue(longest)?.key == longest)
    #expect(IssuePicker.typedIssue(longest + "2") == nil)
    #expect(IssuePicker.typedIssue("#" + String(repeating: "1", count: IssueReport.maximumKeyLength)) == nil)
    #expect(IssuePicker.typedIssue(String(repeating: "x", count: 10000)) == nil)
    #expect(IssuePicker.typedIssue("ACM-" + String(repeating: "4", count: 10000)) == nil)
    let longAddress = "https://acme.example/browse/ACM-412?" + String(repeating: "a", count: 10000)
    #expect(IssuePicker.typedIssue(longAddress) == nil)
}

@MainActor
@Test func `typed text of 10,000 characters is searched for as words, never looked up`() async {
    let tracker = CountingTracker(sampleJira)
    let picker = IssuePicker.webShop(tracker: tracker)
    let text = String(repeating: "x", count: 10000)

    picker.text = text
    await picker.search()

    #expect(tracker.calls == ["search \(text)"])
    #expect(picker.lines == ["#assigned", "loading assigned"])
}
