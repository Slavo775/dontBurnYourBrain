@testable import DontBurnCore
import Foundation
import Testing

// The issue picker's list: its parts and their order, what typed text does
// to it, and the selection. Keys are the sample ones and titles are invented.

private let checkout = SampleData.issues[0]
private let currency = SampleData.issues[1]
private let release = SampleData.issues[2]
private let timeout = SampleData.otherIssues[0]

// MARK: - Parts and their order

@MainActor
@Test func `with nothing typed it lists the current issue's actions, the earlier issues, then those assigned`(
) async throws {
    let address = try #require(checkout.webAddress)
    let picker = IssuePicker.webShop(
        current: checkout, earlier: [timeout], tracker: SampleIssueTracker(others: SampleData.otherIssues),
    )
    await picker.loadAssigned()

    #expect(picker.rows == [
        .heading(.current), .open(key: "ACM-412", address: address), .takeOff(key: "ACM-412"),
        .heading(.earlier), .issue(timeout),
        .heading(.assigned), .issue(currency), .issue(release),
    ])
}

@MainActor
@Test func `before the tracker answers, its part says it is loading, and the rest shows at once`() async {
    let tracker = CountingTracker(SampleIssueTracker())
    let picker = IssuePicker.webShop(current: checkout, earlier: [timeout], tracker: tracker)

    #expect(picker.lines == [
        "#current", "open ACM-412", "take ACM-412 off", "#earlier", "ACM-436", "#assigned", "loading assigned",
    ])
    #expect(tracker.calls.isEmpty)

    await picker.loadAssigned()
    #expect(picker.lines.suffix(3) == ["#assigned", "ACM-415", "ACM-398"])
}

/// Holds the picker a tracker's call looks at, and what it saw.
@MainActor
private final class PickerProbe {
    var picker: IssuePicker?
    var seen: [[String]] = []
}

@MainActor
@Test func `while the tracker is asked, its part says it is loading`() async {
    let probe = PickerProbe()
    let tracker = CountingTracker(SampleIssueTracker()) { _ in probe.seen.append(probe.picker?.lines ?? []) }
    let picker = IssuePicker.webShop(tracker: tracker)
    probe.picker = picker

    await picker.loadAssigned()

    #expect(probe.seen == [["#assigned", "loading assigned"]])
    #expect(picker.lines == ["#assigned", "ACM-412", "ACM-415", "ACM-398"])
}

@MainActor
@Test func `an issue shows once, in its first part, and the current one never shows as an issue`() async {
    let picker = IssuePicker.webShop(current: checkout, earlier: [release, checkout], tracker: SampleIssueTracker())
    await picker.loadAssigned()

    #expect(picker.lines == [
        "#current", "open ACM-412", "take ACM-412 off", "#earlier", "ACM-398", "#assigned", "ACM-415",
    ])
}

@MainActor
@Test(arguments: [
    nil, "http://acme.example/browse/ACM-413", "https://dev\(atSign)acme.example/browse/ACM-413",
] as [String?])
func `a current issue without an https address has no line to open it`(address: String?) {
    let current = DontBurnCore.Issue(
        trackerKind: nil, key: "ACM-413", title: "App icon looks blurry",
        webAddress: address.flatMap { URL(string: $0) },
    )
    let picker = IssuePicker.webShop(current: current, tracker: nil)

    #expect(picker.lines == ["#current", "take ACM-413 off"])
}

@MainActor
@Test func `with no issue anywhere the picker says there are none`() async {
    let noTracker = IssuePicker.webShop(tracker: nil)
    let emptyTracker = IssuePicker.webShop(tracker: SampleIssueTracker(issues: []))
    await emptyTracker.loadAssigned()

    #expect(noTracker.rows == [.noIssues])
    #expect(emptyTracker.rows == [.noIssues])
    #expect(noTracker.selectedRow == nil)
}

@MainActor
@Test func `a tracker that fails says so in its own part, and the rest still shows`() async throws {
    let picker = IssuePicker.webShop(current: checkout, earlier: [timeout], tracker: FailingTracker())
    await picker.loadAssigned()

    #expect(picker.lines.suffix(4) == ["#earlier", "ACM-436", "#assigned", "failed assigned"])
    #expect(try #require(picker.error(of: .assigned)) as? IssueTrackerError == .unreachable)
    for section in [IssuePicker.Section.current, .earlier, .found] {
        #expect(picker.error(of: section) == nil)
    }
}

@MainActor
@Test func `a tracker whose adapter could not be made shows why where the assigned issues would be`() async throws {
    let picker = IssuePicker(
        title: "Web shop", current: nil, earlier: [timeout],
        tracker: IssuePicker.Tracker(
            name: "Acme Jira", kind: .jira, adapter: .failure(IssueTrackerError.signInRefused),
        ),
        clock: SkippingClock(),
    )
    await picker.loadAssigned()
    picker.text = "pay"
    await picker.search()

    #expect(picker.lines == ["#earlier", "ACM-436", "#assigned", "failed assigned"])
    #expect(try #require(picker.error(of: .assigned)) as? IssueTrackerError == .signInRefused)
    #expect(!picker.canSearch)
}

@MainActor
@Test func `a tracker that cannot list the user's issues has no part for them, and is not asked`() async {
    let tracker = CountingTracker(SampleIssueTracker(capabilities: [.search, .lookUp]))
    let picker = IssuePicker.webShop(earlier: [timeout], tracker: tracker)
    await picker.loadAssigned()

    #expect(picker.lines == ["#earlier", "ACM-436"])
    #expect(tracker.calls.isEmpty)
}

@MainActor
@Test func `the issues assigned to the user are asked for once`() async {
    let tracker = CountingTracker(SampleIssueTracker())
    let picker = IssuePicker.webShop(tracker: tracker)

    await picker.loadAssigned()
    await picker.loadAssigned()

    #expect(tracker.calls == ["myIssues"])
}

@MainActor
@Test func `a load that is cancelled keeps nothing, and the next one asks again`() async {
    let cancelled = CountingTracker(FailingTracker(error: CancellationError()))
    let picker = IssuePicker.webShop(tracker: cancelled)
    await picker.loadAssigned()
    #expect(picker.assigned == nil)
    #expect(picker.lines == ["#assigned", "loading assigned"])

    // A load whose task was cancelled keeps nothing either, whatever the tracker threw.
    let unreachable = IssuePicker.webShop(tracker: FailingTracker())
    let task = Task { await unreachable.loadAssigned() }
    task.cancel()
    await task.value
    #expect(unreachable.assigned == nil)

    await picker.loadAssigned()
    #expect(cancelled.calls == ["myIssues", "myIssues"])
}

@MainActor
@Test func `the tracker's titles are held to the agent's rule before they show`() async {
    let titles = ["  Trimmed title  ", "Moves \u{202E}the text", String(repeating: "a", count: 256), "Tag\u{E0041}"]
    let issues = titles.enumerated().map { acmeIssue(500 + $0.offset, $0.element) }
    let picker = IssuePicker.webShop(tracker: SampleIssueTracker(issues: issues))
    await picker.loadAssigned()

    let shown = picker.rows.compactMap { row -> String? in
        if case let .issue(issue) = row {
            issue.title
        } else {
            nil
        }
    }
    #expect(shown == ["Trimmed title", "", "", ""])
}

// MARK: - Without a tracker

@MainActor
@Test func `without a tracker the picker offers the earlier issues and a typed key only`() async {
    let picker = IssuePicker.webShop(current: checkout, earlier: [currency, release], tracker: nil)
    await picker.loadAssigned()
    #expect(picker.lines == ["#current", "open ACM-412", "take ACM-412 off", "#earlier", "ACM-415", "ACM-398"])
    #expect(!picker.canSearch)

    picker.text = "acm-500"
    await picker.search()
    #expect(picker.rows == [.use(DontBurnCore.Issue(trackerKind: nil, key: "ACM-500", title: ""))])

    picker.text = "release"
    #expect(picker.lines == ["#earlier", "ACM-398"])

    picker.text = "invoice"
    #expect(picker.rows == [.noMatch])
}

// MARK: - Typed text

@MainActor
@Test func `typed text narrows the earlier and the assigned issues by key or title, in any case`() async {
    let picker = IssuePicker.webShop(
        current: checkout, earlier: [timeout, release], tracker: SampleIssueTracker(capabilities: [.listMyIssues]),
    )
    await picker.loadAssigned()

    picker.text = "PAYMENT"
    #expect(picker.lines == ["#earlier", "ACM-436"])
    picker.text = "41"
    #expect(picker.lines == ["#assigned", "ACM-415"])
    picker.text = "  the  "
    #expect(picker.lines == ["#earlier", "ACM-398", "#assigned", "ACM-415"])
}

@MainActor
@Test func `a typed key is offered first, with the title and address the picker knows for it`() async {
    let picker = IssuePicker.webShop(earlier: [timeout], tracker: SampleIssueTracker(capabilities: [.listMyIssues]))
    await picker.loadAssigned()

    picker.text = "acm-436"
    #expect(picker.rows.first == .use(timeout))
    picker.text = "ACM-415"
    #expect(picker.rows.first == .use(currency))
    picker.text = "https://acme.example/browse/ACM-999"
    #expect(picker.rows == [.use(DontBurnCore.Issue(
        trackerKind: nil, key: "ACM-999", title: "", webAddress: URL(string: "https://acme.example/browse/ACM-999"),
    ))])
}

@MainActor
@Test func `a typed key that is listed shows once, as its line to use it, with its title and address`() async {
    let picker = IssuePicker.webShop(
        current: checkout, earlier: [timeout], tracker: SampleIssueTracker(capabilities: [.listMyIssues]),
    )
    await picker.loadAssigned()

    picker.text = "ACM-415"
    #expect(picker.rows == [.use(currency)])
    picker.text = "acm-436"
    #expect(picker.rows == [.use(timeout)])
    picker.text = "ACM-412"
    #expect(picker.rows == [.use(checkout)])
}

@MainActor
@Test func `the tracker's part stays while it loads or after it failed, when nothing else is left`() async {
    let loading = IssuePicker.webShop(earlier: [timeout], tracker: SampleIssueTracker())
    loading.text = "zzz"
    #expect(loading.lines == ["#assigned", "loading assigned", "#found", "loading found"])

    let failed = IssuePicker.webShop(earlier: [timeout], tracker: FailingTracker())
    await failed.loadAssigned()
    failed.text = "zzz"
    await failed.search()
    #expect(failed.lines == ["#assigned", "failed assigned", "#found", "failed found"])
}

@MainActor
@Test func `blank text counts as nothing typed`() async {
    let tracker = CountingTracker(SampleIssueTracker())
    let picker = IssuePicker.webShop(current: checkout, tracker: tracker)
    picker.text = " \n\t "
    await picker.search()

    #expect(picker.lines.prefix(3) == ["#current", "open ACM-412", "take ACM-412 off"])
    #expect(tracker.calls.isEmpty)
}

// MARK: - Selection

@MainActor
@Test func `the first line that does something is selected, and the arrows step over headings and status lines`(
) throws {
    let open = try IssuePicker.Row.open(key: "ACM-412", address: #require(checkout.webAddress))
    let picker = IssuePicker.webShop(current: checkout, earlier: [timeout], tracker: SampleIssueTracker())
    #expect(picker.lines.last == "loading assigned")
    #expect(picker.selectedRow == open)

    picker.moveSelection(by: 1)
    #expect(picker.selectedRow == .takeOff(key: "ACM-412"))
    picker.moveSelection(by: 1)
    #expect(picker.selectedRow == .issue(timeout))
    // At the end it stays: the loading line is never selected, and nothing wraps around.
    picker.moveSelection(by: 1)
    #expect(picker.selectedRow == .issue(timeout))
    picker.moveSelection(by: -9)
    #expect(picker.selectedRow == open)
}

@MainActor
@Test func `a change of the typed text selects the first line again, and the same text keeps the selection`() {
    let picker = IssuePicker.webShop(earlier: [timeout, release, currency], tracker: nil)
    picker.moveSelection(by: 2)
    #expect(picker.selectedRow == .issue(currency))

    picker.text = "e"
    #expect(picker.selectedRow == .issue(timeout))
    picker.moveSelection(by: 1)
    picker.text = "e"
    #expect(picker.selectedRow == .issue(release))
}

@MainActor
@Test func `with nothing to choose there is no selection, and the arrows do nothing`() {
    let picker = IssuePicker.webShop(tracker: nil)
    picker.text = "nothing here"

    picker.moveSelection(by: 1)

    #expect(picker.rows == [.noMatch])
    #expect(picker.selectedRow == nil)
}

@Test func `only the lines that do something are choosable`() throws {
    let address = try #require(checkout.webAddress)
    let choosable: [IssuePicker.Row] = [.open(key: "ACM-412", address: address), .takeOff(key: "ACM-412"),
                                        .use(checkout), .issue(checkout)]
    let others: [IssuePicker.Row] = [.heading(.current), .loading(.found), .failed(.assigned), .noMatch, .noIssues]

    #expect(choosable.map(\.isChoosable) == [true, true, true, true])
    #expect(others.map(\.isChoosable) == [false, false, false, false, false])
}
