@testable import DontBurnCore
import Foundation
import Testing

// MARK: - Issue

@Test(arguments: [
    "file:///code/acme-web/README.md", "javascript:alert(1)", "ftp://acme.example/ACM-412",
    "ssh://acme.example", "x-man-page://ls", "data:text/html,ACM-412", "acme.example/browse/ACM-412",
])
func `an issue drops a web address that is not https or http`(address: String) throws {
    let url = try #require(URL(string: address))

    let issue = DontBurnCore.Issue(trackerKind: .jira, key: "ACM-412", title: "Checkout", webAddress: url)

    #expect(issue.webAddress == nil)
}

@Test(arguments: [
    "https://acme.example/browse/ACM-412", "http://acme.example/browse/ACM-412",
    "HTTPS://acme.example/browse/ACM-412", "Http://acme.example",
])
func `an issue keeps an https or http address in any case`(address: String) throws {
    let url = try #require(URL(string: address))

    let issue = DontBurnCore.Issue(trackerKind: .jira, key: "ACM-412", title: "Checkout", webAddress: url)

    #expect(issue.webAddress == url)
}

@Test func `an issue without an address has none, and one typed by hand has no tracker kind`() {
    let issue = DontBurnCore.Issue(trackerKind: nil, key: "ACM-500", title: "Typed by hand")

    #expect(issue.webAddress == nil)
    #expect(issue.trackerKind == nil)
}

@Test func `the stored tracker kinds keep their names`() {
    #expect(TrackerKind.allCases.map(\.rawValue) == ["jira", "trello", "tasksApp", "ownTasks"])
}

// MARK: - The sample tracker

/// Whether `tracker` keeps time, asked without naming the tracker, as a view asks.
private func keepsTime(_ tracker: any IssueTracking) -> Bool {
    tracker.capabilities.contains(.keepTime)
}

private let withoutKeepTime = Set(TrackerCapability.allCases).subtracting([.keepTime])

@Test func `a caller asks a tracker whether it keeps time without naming it`() {
    let trackers: [any IssueTracking] = [
        SampleIssueTracker(), SampleIssueTracker(capabilities: withoutKeepTime), SampleIssueTracker(capabilities: []),
    ]

    #expect(trackers.map(keepsTime) == [true, false, false])
    // Its issues are fixed, so it changes none.
    #expect(SampleIssueTracker().capabilities == Set(TrackerCapability.allCases).subtracting([
        .createAndEdit, .createIssue, .listOpenIssues, .finishIssue, .addNote, .takeTasks,
        .keepAnyTime,
    ]))
}

@Test(arguments: [Set(TrackerCapability.allCases), withoutKeepTime])
func `a tracker with its capabilities lists, searches and looks up`(capabilities: Set<TrackerCapability>) async throws {
    let tracker: any IssueTracking = SampleIssueTracker(capabilities: capabilities)

    #expect(try await tracker.myIssues() == SampleData.issues)
    #expect(try await tracker.search("ACM-415").map(\.key) == ["ACM-415"])
    #expect(try await tracker.issue(for: "ACM-398")?.key == "ACM-398")
}

@Test func `each method throws unsupported when its capability is missing`() async {
    let none: any IssueTracking = SampleIssueTracker(capabilities: [])

    await #expect(throws: IssueTrackerError.unsupported(.listMyIssues)) { try await none.myIssues() }
    await #expect(throws: IssueTrackerError.unsupported(.search)) { try await none.search("ACM") }
    await #expect(throws: IssueTrackerError.unsupported(.lookUp)) { try await none.issue(for: "ACM-412") }
}

@Test func `each capability is needed only by its own method`() async throws {
    let lister = SampleIssueTracker(capabilities: [.listMyIssues])
    let searcher = SampleIssueTracker(capabilities: [.search])
    let finder = SampleIssueTracker(capabilities: [.lookUp])

    #expect(try await lister.myIssues().count == 3)
    await #expect(throws: IssueTrackerError.unsupported(.search)) { try await lister.search("ACM") }
    #expect(try await searcher.search("ACM").count == 3)
    await #expect(throws: IssueTrackerError.unsupported(.lookUp)) { try await searcher.issue(for: "ACM-412") }
    #expect(try await finder.issue(for: "ACM-412") != nil)
    await #expect(throws: IssueTrackerError.unsupported(.listMyIssues)) { try await finder.myIssues() }
}

@Test func `search matches the key or the title in any case`() async throws {
    let tracker = SampleIssueTracker()

    #expect(try await tracker.search("acm-41").map(\.key) == ["ACM-412", "ACM-415"])
    #expect(try await tracker.search("CURRENCY").map(\.key) == ["ACM-415"])
    #expect(try await tracker.search("  mobile app\n").map(\.key) == ["ACM-398"])
    #expect(try await tracker.search("GLX-88").isEmpty)
}

@Test(arguments: ["", "   ", "\n\t"])
func `a blank search matches nothing`(text: String) async throws {
    #expect(try await SampleIssueTracker().search(text).isEmpty)
}

@Test func `lookup finds an issue by its key in any case or by its web address`() async throws {
    let tracker = SampleIssueTracker()

    #expect(try await tracker.issue(for: "acm-412")?.key == "ACM-412")
    #expect(try await tracker.issue(for: " ACM-415\n")?.key == "ACM-415")
    #expect(try await tracker.issue(for: "https://acme.example/browse/ACM-398")?.key == "ACM-398")
}

@Test(arguments: ["ACM-41", "ACM-4120", "ACM-999", "", "https://acme.example/browse/ACM-999", "Checkout"])
func `lookup finds nothing for a part of a key, an unknown key or a title`(reference: String) async throws {
    #expect(try await SampleIssueTracker().issue(for: reference) == nil)
}

@Test func `the sample issues are Acme's Jira issues with https addresses on its tracker`() {
    #expect(SampleData.issues.map(\.key) == ["ACM-412", "ACM-415", "ACM-398"])
    #expect(SampleData.issues.allSatisfy { $0.trackerKind == .jira })
    #expect(SampleData.issues.map { $0.webAddress?.absoluteString } == SampleData.issues.map {
        "https://acme.example/browse/\($0.key)"
    })
}

// MARK: - Secrets in memory

@Test func `secrets in memory are saved, replaced, read and removed by reference`() throws {
    let secrets: any SecretStoring = InMemorySecrets()
    let acme = "acme-account"
    let globex = "globex-account"

    #expect(try secrets.secret(for: acme) == nil)
    try secrets.save("first-sample-value", for: acme)
    try secrets.save("globex-sample-value", for: globex)
    #expect(try secrets.secret(for: acme) == "first-sample-value")

    try secrets.save("second-sample-value", for: acme)
    #expect(try secrets.secret(for: acme) == "second-sample-value")

    try secrets.removeSecret(for: acme)
    #expect(try secrets.secret(for: acme) == nil)
    #expect(try secrets.secret(for: globex) == "globex-sample-value")
}

@Test func `removing a secret that is not there does nothing`() {
    let secrets = InMemorySecrets()

    secrets.removeSecret(for: "acme-account")

    #expect(secrets.secret(for: "acme-account") == nil)
}

@Test func `two stores in memory share nothing`() {
    let first = InMemorySecrets()
    let second = InMemorySecrets()

    first.save("sample-value", for: "acme-account")

    #expect(second.secret(for: "acme-account") == nil)
}

@Test func `secrets in memory take concurrent writes without losing one`() async {
    let secrets = InMemorySecrets()

    await withTaskGroup(of: Void.self) { group in
        for index in 0 ..< 100 {
            group.addTask { secrets.save("value-\(index)", for: "account-\(index)") }
        }
    }

    #expect((0 ..< 100).allSatisfy { secrets.secret(for: "account-\($0)") == "value-\($0)" })
}
