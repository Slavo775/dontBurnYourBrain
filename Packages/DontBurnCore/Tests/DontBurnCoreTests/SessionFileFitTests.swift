@testable import DontBurnCore
import Foundation
import Testing

// The sessions file never holds more than a load reads: what does not fit
// goes, ended sessions' issues first, then live sessions' earlier issues,
// then their current ones, the least recently active session first, and no
// session ever goes. Sizes are measured from the encoded store.

private let limit = SessionStore.maximumFileSize

/// The largest report the tool accepts: a key of 40 characters, a title of
/// 255 four-byte scalars, and an address of 2,048 bytes, most of them
/// slashes, which the encoder writes as two bytes each.
private func largestReport(_ number: Int) throws -> IssueReport {
    let base = "https://acme.example/"
    return try IssueReport(
        key: "ACM-" + String(format: "%036d", number),
        title: String(repeating: "\u{1F680}", count: IssueReport.maximumTitleLength),
        address: base + String(repeating: "/", count: IssueReport.maximumAddressLength - base.utf8.count),
    )
}

/// The issues of one session at their largest: `earlier` earlier issues and
/// a current one, numbered from `first`.
private func largestIssues(from first: Int, earlier: Int = SessionIssues.earlierLimit) throws -> SessionIssues {
    var issues = SessionIssues()
    for number in first ... first + earlier {
        try issues.take(largestReport(number))
    }
    return issues
}

private func sessionID(_ index: Int) -> String {
    String(format: "00000000-0000-4000-8000-%012d", 100 + index)
}

/// `count` live sessions, each in its own `claude` process, the one at
/// `index` last active at +`index`, with `issues(index)`.
private func liveSessions(_ count: Int, issues: (Int) throws -> SessionIssues?) throws -> SessionStore {
    var store = SessionStore()
    var event = try HookLine.event("SessionStart", ["source": "startup"])
    for index in 0 ..< count {
        event.sessionID = sessionID(index)
        event.processID = Int32(40000 + index)
        store.apply(event, at: HookLine.time(TimeInterval(index)))
    }
    for index in 0 ..< count {
        store.sessions[index].issues = try issues(index)
    }
    return store
}

/// The indices of `store`'s sessions, the least recently active first.
private func byActivity(_ store: SessionStore) -> [Int] {
    store.sessions.indices.sorted { store.sessions[$0].lastActivity < store.sessions[$1].lastActivity }
}

/// Whether `first` and `second` hold the same JSON, of the same size.
///
/// Not the same bytes: `JSONEncoder` without `.sortedKeys` can write a
/// struct's keys in another order each time it encodes the same value.
private func sameJSON(_ first: Data, _ second: Data) throws -> Bool {
    let objects = try [first, second].map { try JSONSerialization.jsonObject(with: $0) as? NSDictionary }
    return first.count == second.count && objects[0] != nil && objects[0] == objects[1]
}

/// Whether `flags` is some `false` and then only `true`, with at least one of each.
private func isFalseThenTrue(_ flags: [Bool]) -> Bool {
    guard let first = flags.firstIndex(of: true), first > 0 else { return false }
    return flags[first...].allSatisfy(\.self)
}

// MARK: - Within the limit

@Test func `a store within the limit is left as it is, and the file is its encoding`() throws {
    var store = try liveSessions(3) { try largestIssues(from: $0 * 100) }
    try store.endedIssues.remember(largestIssues(from: 9000), of: "ended", since: HookLine.start)
    let before = store

    let text = try store.fitFile()

    #expect(store == before)
    #expect(try sameJSON(text, JSONEncoder().encode(before)))
    try withTemporaryFolder { temporary in
        try before.save(in: temporary.url)
        #expect(try sameJSON(Data(contentsOf: temporary.url.appending(path: SessionStore.fileName)), text))
    }
}

@Test func `an empty store is left empty, and its file is an empty list`() throws {
    var store = SessionStore()
    let text = try store.fitFile()

    #expect(store == SessionStore())
    #expect(String(bytes: text, encoding: .utf8) == #"{"sessions":[]}"#)
}

// MARK: - Past the limit

@Test func `ended issues go first: 200 of the largest fit, with every live session and the newest ended`() throws {
    var store = try liveSessions(3) { try largestIssues(from: $0 * 100) }
    for index in 0 ..< EndedIssues.limit {
        let since = HookLine.time(TimeInterval(index - 1000))
        try store.endedIssues.remember(largestIssues(from: 10000 + index * 100), of: "ended-\(index)", since: since)
    }
    #expect(try JSONEncoder().encode(store).count > 10 * limit)

    try withTemporaryFolder { temporary in
        try store.save(in: temporary.url)
        let saved = try Data(contentsOf: temporary.url.appending(path: SessionStore.fileName))
        var loaded = SessionStore.load(in: temporary.url)

        #expect(saved.count <= limit)
        #expect(loaded.sessions == store.sessions)
        let kept = (0 ..< EndedIssues.limit).map { loaded.endedIssues.take("ended-\($0)") != nil }
        #expect(isFalseThenTrue(kept))
        #expect(loaded.endedIssues.isEmpty)
        var newest = SessionStore.load(in: temporary.url)
        let last = EndedIssues.limit - 1
        #expect(try newest.endedIssues.take("ended-\(last)") == largestIssues(from: 10000 + last * 100))
    }
}

@Test func `then earlier issues go, oldest first, from the least recently active session`() throws {
    var store = try liveSessions(30) { try largestIssues(from: $0 * 100) }
    // The session listed first is the one active last.
    var prompt = try HookLine.event("UserPromptSubmit")
    prompt.sessionID = sessionID(0)
    prompt.processID = 40000
    store.apply(prompt, at: HookLine.time(100))
    #expect(try JSONEncoder().encode(store).count > limit)
    var fitted = store

    let text = try fitted.fitFile()

    #expect(text.count <= limit)
    #expect(fitted.sessions.map(\.id) == store.sessions.map(\.id))
    #expect(fitted.sessions.map { $0.issues?.current } == store.sessions.map { $0.issues?.current })
    #expect(fitted.sessions[0].issues == store.sessions[0].issues)
    let counts = byActivity(fitted).map { fitted.sessions[$0].issues?.earlier.count ?? 0 }
    #expect(counts == counts.sorted())
    #expect(counts.first == 0)
    #expect(counts.last == SessionIssues.earlierLimit)
    for (left, original) in zip(fitted.sessions, store.sessions) {
        let earlier = left.issues?.earlier ?? []
        #expect(earlier == Array(original.issues?.earlier.prefix(earlier.count) ?? []))
    }
}

@Test func `then current issues go, from the least recently active session, and no session ever goes`() throws {
    let count = 300
    // Only the session active last has earlier issues, and they still go before any current one.
    let store = try liveSessions(count) { try largestIssues(from: $0 * 100, earlier: $0 == count - 1 ? 10 : 0) }
    #expect(try JSONEncoder().encode(store).count > limit)
    var fitted = store

    let text = try fitted.fitFile()

    #expect(text.count <= limit)
    #expect(fitted.sessions.map(\.id) == store.sessions.map(\.id))
    #expect(fitted.sessions.allSatisfy { $0.issues?.earlier.isEmpty ?? true })
    #expect(fitted.sessions.allSatisfy { $0.issues == nil || $0.issues?.current != nil })
    #expect(isFalseThenTrue(byActivity(fitted).map { fitted.sessions[$0].issues != nil }))
    for (left, original) in zip(fitted.sessions, store.sessions) where left.issues != nil {
        #expect(left.issues?.current == original.issues?.current)
    }
}

@Test func `after fitting, memory encodes to the file that is written, which loads back the same`() throws {
    var store = try liveSessions(30) { try largestIssues(from: $0 * 100) }
    for index in 0 ..< 20 {
        let since = HookLine.time(TimeInterval(index))
        try store.endedIssues.remember(largestIssues(from: 50000 + index * 100), of: "ended-\(index)", since: since)
    }

    let text = try store.fitFile()

    #expect(try sameJSON(JSONEncoder().encode(store), text))
    try withTemporaryFolder { temporary in
        try store.save(in: temporary.url)
        #expect(try sameJSON(Data(contentsOf: temporary.url.appending(path: SessionStore.fileName)), text))
        #expect(SessionStore.load(in: temporary.url) == store)
    }
}

@Test func `rows that pass the limit with no issue at all are all kept, and fitting stops`() throws {
    var store = try liveSessions(4000) { _ in nil }
    let before = store
    let text = try store.fitFile()

    #expect(text.count > limit)
    #expect(store == before)
}
