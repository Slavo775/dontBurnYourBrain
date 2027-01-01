@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #189: Proposed and Time review show the issue's title, looked up in
// the tracker when only the key is known. Each opening makes each account's
// tracker at most once, each key is looked up once for the run, a row's own
// title wins, and a failure leaves the key alone until the next opening.
// Keys are the sample ones. Titles are the sample ones, or invented.

// MARK: - Once per key

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a key is looked up once, even when the page opens again while it runs and after it ended`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    // Two rows of one key, as on two days.
    let rows = [desk.row("ACM-436"), desk.row("ACM-436")]
    tracker.hold("look up ACM-436")

    desk.titles.beginOpening()
    let first = desk.titles.lookUp(rows)
    try await tracker.waitUntilHolding("look up ACM-436")
    // While it loads, the row shows the key alone.
    #expect(desk.titles.title(of: rows[0]) == nil)
    try await desk.open(rows)
    tracker.release("look up ACM-436")
    try await ended(first)
    try await desk.open(rows)

    #expect(tracker.calls("look up") == ["look up ACM-436"])
    #expect(desk.makes == ["Acme Jira ACM"])
    #expect(rows.map { desk.titles.title(of: $0) } == [paymentTitle, paymentTitle])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `an opening makes an account's tracker once, a later day in it reuses it, and the next opening makes it again`(
) async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)

    try await desk.open([desk.row("ACM-436"), desk.row("ACM-441")])
    // Another day of the same opening, as Time review's day change.
    try await ended(desk.titles.lookUp([desk.row("ACM-415")]))
    #expect(desk.makes == ["Acme Jira ACM"])
    try await desk.open([desk.row("ACM-447")])

    #expect(desk.makes == ["Acme Jira ACM", "Acme Jira ACM"])
    // The lookups of one call run at once, so their order is not kept.
    #expect(tracker.calls("look up").sorted() == [
        "look up ACM-415", "look up ACM-436", "look up ACM-441", "look up ACM-447",
    ])
}

// MARK: - A row's own title

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a row's own title, from the agent or an entry, wins over a looked-up one and starts no lookup`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    let agents = desk.row("ACM-436", title: "Invented agent's title")

    try await desk.open([agents])
    #expect(tracker.calls.isEmpty)
    #expect(desk.makes.isEmpty)
    #expect(desk.titles.title(of: agents) == "Invented agent's title")

    // A row with an empty title, as one with only accepted time has, gets
    // the key looked up. The row with its own still shows its own.
    let accepted = desk.row("ACM-436", title: "")
    try await desk.open([accepted])
    #expect(desk.titles.title(of: accepted) == paymentTitle)
    #expect(desk.titles.title(of: agents) == "Invented agent's title")
    #expect(tracker.calls("look up") == ["look up ACM-436"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a row with no tracker account or no issue starts no lookup and shows no title`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    let noAccount = IssueTitles.Wanted(key: "GLX-88", ownTitle: nil, account: nil, scope: nil)
    let noIssue = IssueTitles.Wanted(key: nil, ownTitle: nil, account: desk.jira, scope: "ACM")

    try await desk.open([noAccount, noIssue])

    #expect(desk.makes.isEmpty)
    #expect(tracker.calls.isEmpty)
    #expect(desk.titles.title(of: noAccount) == nil)
    #expect(desk.titles.title(of: noIssue) == nil)
}

// MARK: - Answers and failures

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a lookup that fails leaves the key alone, never as not found, and the next opening asks again`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    let row = desk.row("ACM-436")
    tracker.fail("look up ACM-436", with: IssueTrackerError.unreachable)

    try await desk.open([row])
    #expect(desk.titles.title(of: row) == nil)
    try await desk.open([row])

    #expect(desk.titles.title(of: row) == paymentTitle)
    #expect(tracker.calls("look up") == ["look up ACM-436", "look up ACM-436"])
    #expect(desk.makes == ["Acme Jira ACM", "Acme Jira ACM"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a key the tracker knows no issue for is not asked again for the run`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    let row = desk.row("ACM-999")

    try await desk.open([row])
    try await desk.open([row])

    #expect(desk.titles.title(of: row) == nil)
    #expect(tracker.calls("look up") == ["look up ACM-999"])
    #expect(desk.makes == ["Acme Jira ACM"])
}

/// Card #264: the answers of a run of months are not all kept.
@MainActor
@Test(.timeLimit(.minutes(1)))
func `the latest 500 answers are kept, and the oldest is forgotten and asked again`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    let first = desk.row("ACM-436"), second = desk.row("ACM-999")
    try await desk.open([first])
    try await desk.open([second])
    try await desk.open((1 ... IssueTitles.mostKept - 2).map { desk.row("GLX-\($0)") })
    #expect(desk.titles.title(of: first) == paymentTitle)

    try await desk.open([desk.row("GLX-\(IssueTitles.mostKept - 1)")])

    #expect(desk.titles.title(of: first) == nil)
    try await desk.open([second])
    #expect(tracker.calls("look up").count == IssueTitles.mostKept + 1)
    try await desk.open([first])
    #expect(tracker.calls("look up").count == IssueTitles.mostKept + 2)
    #expect(desk.titles.title(of: first) == paymentTitle)
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a tracker that cannot look issues up, or cannot tell about the key, is not asked, and a later one is`(
) async throws {
    let keepsTimeOnly = WorklogTracker(capabilities: [.keepTime])
    let desk = TitleDesk(keepsTimeOnly)
    let row = desk.row("ACM-436")
    try await desk.open([row])
    #expect(keepsTimeOnly.calls.isEmpty)
    #expect(desk.titles.title(of: row) == nil)

    let unsure = UnsureTracker()
    desk.tracker = unsure
    try await desk.open([row])
    #expect(unsure.calls.isEmpty)
    #expect(desk.titles.title(of: row) == nil)

    // Neither counted as an answer, so a tracker that can look it up is asked.
    let able = WorklogTracker()
    desk.tracker = able
    try await desk.open([row])
    #expect(able.calls("look up") == ["look up ACM-436"])
    #expect(desk.titles.title(of: row) == paymentTitle)
}

// MARK: - A tracker that cannot be made

@MainActor
@Test(.timeLimit(.minutes(1)))
func `an account whose tracker cannot be made is not made again in that opening, even for another day`(
) async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    desk.refused = [desk.jira.id]

    // Two scopes of the refused account, then another day of the same
    // opening, then another account, which is still made.
    try await desk.open([desk.row("ACM-436"), desk.row("ACM-415", scope: "WEB")])
    try await ended(desk.titles.lookUp([desk.row("ACM-441")]))
    try await ended(desk.titles.lookUp([desk.row("GLX-88", account: desk.globex, scope: "GLX")]))

    #expect(desk.makes == ["Acme Jira ACM", "Globex Jira GLX"])
    #expect(tracker.calls("look up") == ["look up GLX-88"])
    #expect(desk.titles.title(of: desk.row("ACM-436")) == nil)

    // The next opening makes it again, once per scope, and the keys get their titles.
    desk.refused = []
    try await desk.open([desk.row("ACM-436"), desk.row("ACM-415", scope: "WEB")])
    #expect(desk.makes == ["Acme Jira ACM", "Globex Jira GLX", "Acme Jira ACM", "Acme Jira WEB"])
    #expect(desk.titles.title(of: desk.row("ACM-436")) == paymentTitle)
    #expect(desk.titles.title(of: desk.row("ACM-415", scope: "WEB")) == SampleData.issues[1].title)
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a refused account is made again at each opening, once`() async throws {
    let tracker = WorklogTracker()
    let desk = TitleDesk(tracker)
    desk.refused = [desk.jira.id]
    let rows = [desk.row("ACM-436"), desk.row("ACM-415")]

    try await desk.open(rows)
    try await desk.open(rows)

    #expect(desk.makes == ["Acme Jira ACM", "Acme Jira ACM"])
    #expect(tracker.calls.isEmpty)
    #expect(rows.map { desk.titles.title(of: $0) } == [nil, nil])
}

// MARK: - At most four at once

@MainActor
@Test(.timeLimit(.minutes(1)))
func `never more than four lookups run at once, and each waiting one starts as one ends`() async throws {
    let gate = GateTracker()
    let desk = TitleDesk(gate)
    var holds = gate.holds.makeAsyncIterator()
    let issues = SampleData.issues + SampleData.otherIssues
    #expect(issues.count > IssueTitles.mostAtOnce)

    desk.titles.beginOpening()
    let lookups = desk.titles.lookUp(issues.map { desk.row($0.key) })
    for _ in 0 ..< IssueTitles.mostAtOnce {
        try #require(await holds.next() != nil)
    }
    #expect(gate.entered == IssueTitles.mostAtOnce)
    for _ in IssueTitles.mostAtOnce ..< issues.count {
        gate.releaseOldest()
        try #require(await holds.next() != nil)
    }
    for _ in 0 ..< IssueTitles.mostAtOnce {
        gate.releaseOldest()
    }
    try await ended(lookups)

    #expect(gate.most == IssueTitles.mostAtOnce)
    #expect(gate.entered == issues.count)
    #expect(issues.map { desk.titles.title(of: desk.row($0.key)) } == issues.map(\.title))
}

// MARK: - The pages' rows

/// Thursday 15 January 2026, 11:40 in Prague, as the sample proposals' test reads them.
private let sampleNow = local(1, 15, 11, 40)

@MainActor
@Test(.timeLimit(.minutes(1)))
func `every sample issue proposal shows a title, ACM-412 its agent's and the others looked up in Jira, a summary none`(
) async throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: sampleNow)
    let log = try SessionScenario.list.agentTime(projects: context.fetch(FetchDescriptor<Project>()), now: sampleNow)
    let proposed = try ProposedTime(
        log: log, ownMinutes: 15, in: context, now: sampleNow, calendar: prague, keepsTime: sampleKeepsTime,
    )
    let tracker = CountingTracker(SampleData.tracker(for: .jira))
    var makes: [String] = []
    let titles = IssueTitles { account, scope in
        makes.append("\(account.displayName) \(scope ?? "-")")
        return tracker
    }

    titles.beginOpening()
    try await ended(titles.lookUp(proposed.proposals))

    #expect(proposed.proposals.map(\.issueKey) == [
        "ACM-412", "ACM-436", "summary:fix the checkout redirect loop", "summary:", "ACM-415",
    ])
    #expect(proposed.proposals.map { titles.title(of: $0) } == [
        "Checkout redirect loops on the payment page", paymentTitle, nil, nil, SampleData.issues[1].title,
    ])
    #expect(tracker.calls.sorted() == ["issue ACM-415", "issue ACM-436"])
    #expect(makes == ["Acme Jira ACM"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a Time review row of accepted or sent time is looked up in the account its worklog went to`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    let accepted = AcceptedProposal(day: prague.startOfDay(for: nine), projectID: desk.webShop.id, issueKey: "ACM-436")
    accepted.minutes = 30
    accepted.start = at(120)
    desk.context.insert(accepted)
    try desk.sentPush("ACM-447", id: "30001", minutes: 15)
    // Web shop moved to another account after the send.
    let globex = TrackerAccount(kind: .jira, baseAddress: "https://globex.example", displayName: "Globex Jira")
    desk.context.insert(globex)
    desk.webShop.trackerAccount = globex
    try desk.context.save()
    let rows = try desk.review().rows
    let tracker = CountingTracker(SampleData.tracker(for: .jira))
    var makes: [String] = []
    let titles = IssueTitles { account, scope in
        makes.append("\(account.displayName) \(scope ?? "-")")
        return tracker
    }

    titles.beginOpening()
    try await ended(titles.lookUp(rows))

    let shown = Dictionary(uniqueKeysWithValues: rows.compactMap { row in
        row.issue.map { ($0.key, titles.title(of: row)) }
    })
    #expect(shown == [
        "ACM-412": issue412.title, "ACM-436": paymentTitle, "ACM-447": SampleData.otherIssues[2].title,
    ])
    #expect(tracker.calls.sorted() == ["issue ACM-436", "issue ACM-447"])
    #expect(makes.sorted() == ["Acme Jira ACM", "Globex Jira ACM"])
}
