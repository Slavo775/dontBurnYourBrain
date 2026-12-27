@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

// Card #111's desk: card #110's review desk, with a tracker that keeps
// worklogs in memory, writes down every call, and fails the calls it is told
// to, or holds until the test lets it go. Nothing reaches the network.

/// Acme's Jira as a sample tracker that knows ``SampleData/otherIssues`` too
/// and keeps worklogs, which writes down each call as `verb key`, such as
/// `add ACM-412` or `read ACM-398 20002`, fails the calls it was told to, and
/// holds a call it was told to hold until ``release(_:)``.
final class WorklogTracker: IssueTracking {
    private struct State {
        var calls: [String] = []
        var failures: [String: [any Error & Sendable]] = [:]
        var lost: [String: any Error & Sendable] = [:]
        var holds: Set<String> = []
        var held: [String: CheckedContinuation<Void, Never>] = [:]
        var waiting: [String: [Waiter]] = [:]
    }

    /// A test waiting for a held call, see ``waitUntilHolding(_:)``.
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, Never>
    }

    let capabilities: Set<TrackerCapability>
    private let sample: SampleIssueTracker
    private let state = Mutex(State())

    init(worklogs: [String: [Worklog]] = [:], capabilities: Set<TrackerCapability> = Set(TrackerCapability.allCases)) {
        self.capabilities = capabilities
        sample = SampleIssueTracker(
            capabilities: capabilities, others: SampleData.otherIssues, worklogs: worklogs,
        )
    }

    /// Every call so far, in order.
    var calls: [String] {
        state.withLock { $0.calls }
    }

    /// The calls whose verb is one of `verbs`, in order.
    func calls(_ verbs: String...) -> [String] {
        calls.filter { call in verbs.contains { call.hasPrefix("\($0) ") } }
    }

    /// Makes the next call that starts with `call` throw `error`, once.
    func fail(_ call: String, with error: any Error & Sendable) {
        state.withLock { $0.failures[call, default: []].append(error) }
    }

    /// Makes the next add of `key` take effect and then throw `error`, as an
    /// answer that was lost, or one that came and can't be read.
    func loseAnswer(toAdd key: String, with error: any Error & Sendable = IssueTrackerError.noAnswer) {
        state.withLock { $0.lost["add \(key)"] = error }
    }

    /// Makes the next call that starts with `call` wait, once it is written
    /// down and before it takes effect, until ``release(_:)``.
    func hold(_ call: String) {
        state.withLock { _ = $0.holds.insert(call) }
    }

    /// Lets the call held for `call` go on.
    func release(_ call: String) {
        state.withLock { $0.held.removeValue(forKey: call) }?.resume()
    }

    /// Returns once the call held for `call` waits: at once when it waits
    /// already, or when it starts to. It waits for that event, never for a
    /// time or a count of yields, so a busy machine only makes it later.
    ///
    /// When the test is cancelled first, as its time limit does, it stops
    /// waiting and fails, so a call that is never held fails the test instead
    /// of hanging the run.
    func waitUntilHolding(_ call: String) async throws {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isReady = state.withLock { state in
                    if state.held[call] != nil || Task.isCancelled {
                        return true
                    }
                    state.waiting[call, default: []].append(Waiter(id: id, continuation: continuation))
                    return false
                }
                if isReady {
                    continuation.resume()
                }
            }
        } onCancel: {
            // Taken out under the lock, so it is resumed once, here or by the held call.
            let waiter = state.withLock { state -> Waiter? in
                guard let index = state.waiting[call]?.firstIndex(where: { $0.id == id }) else { return nil }
                return state.waiting[call]?.remove(at: index)
            }
            waiter?.continuation.resume()
        }
        try #require(state.withLock { $0.held[call] != nil }, "\(call) was never held")
    }

    /// Forgets every failure still waiting, as when the network comes back.
    func heal() {
        state.withLock { state in
            state.failures = [:]
            state.lost = [:]
        }
    }

    /// What the tracker keeps for `key` under `id` now, read without writing a call down.
    func kept(_ id: String, on key: String) async throws -> Worklog? {
        try await sample.worklog(id, on: key)
    }

    private func record(_ call: String) throws {
        let failure = state.withLock { state -> (any Error)? in
            state.calls.append(call)
            guard let match = state.failures.keys.sorted().first(where: { call.hasPrefix($0) }),
                  var queued = state.failures[match], !queued.isEmpty
            else { return nil }
            let error = queued.removeFirst()
            state.failures[match] = queued.isEmpty ? nil : queued
            return error
        }
        if let failure {
            throw failure
        }
    }

    private func lostAnswer(_ call: String) -> (any Error)? {
        state.withLock { $0.lost.removeValue(forKey: call) }
    }

    private func waitIfHeld(_ call: String) async {
        let hold = state.withLock { state in
            state.holds.first { call.hasPrefix($0) }.map { state.holds.remove($0) ?? $0 }
        }
        guard let hold else { return }
        await withCheckedContinuation { continuation in
            // Kept and announced under one lock, so no waiter can miss it.
            let waiters = state.withLock { state in
                state.held[hold] = continuation
                return state.waiting.removeValue(forKey: hold) ?? []
            }
            for waiter in waiters {
                waiter.continuation.resume()
            }
        }
    }

    func checkSignIn() async throws {}

    func scopes() async throws -> [TrackerScope] {
        try await sample.scopes()
    }

    func myIssues() async throws -> [DontBurnCore.Issue] {
        try await sample.myIssues()
    }

    func search(_ text: String) async throws -> [DontBurnCore.Issue] {
        try await sample.search(text)
    }

    func issue(for reference: String) async throws -> DontBurnCore.Issue? {
        try record("look up \(reference)")
        await waitIfHeld("look up \(reference)")
        return try await sample.issue(for: reference)
    }

    func addWorklog(_ draft: WorklogDraft, to issueKey: String) async throws -> Worklog {
        try record("add \(issueKey) \(draft.seconds)")
        await waitIfHeld("add \(issueKey) \(draft.seconds)")
        let made = try await sample.addWorklog(draft, to: issueKey)
        if let error = lostAnswer("add \(issueKey)") {
            throw error
        }
        return made
    }

    func updateWorklog(_ id: String, on issueKey: String, seconds: Int, comment: String) async throws -> Worklog {
        try record("update \(issueKey) \(id) \(seconds)")
        return try await sample.updateWorklog(id, on: issueKey, seconds: seconds, comment: comment)
    }

    func removeWorklog(_ id: String, from issueKey: String) async throws {
        try record("remove \(issueKey) \(id)")
        try await sample.removeWorklog(id, from: issueKey)
    }

    func worklog(_ id: String, on issueKey: String) async throws -> Worklog? {
        try record("read \(issueKey) \(id)")
        return try await sample.worklog(id, on: issueKey)
    }

    func worklog(matching draft: WorklogDraft, on issueKey: String, besides ids: Set<String>) async throws -> Worklog? {
        try record("match \(issueKey) \(draft.seconds)")
        return try await sample.worklog(matching: draft, on: issueKey, besides: ids)
    }
}

/// A fixed instant for `sentAt`: Thursday 15 January 2026, 20:00 UTC.
let sentTime = at(660)

extension ReviewDesk {
    /// A sender over the desk that reaches every account through `tracker`, writing starts in Prague's time.
    @MainActor
    func sender(_ tracker: WorklogTracker) -> WorklogSender {
        WorklogSender(context: context, timeZone: prague.timeZone) { _ in tracker }
    }

    /// Prepares the review of nine's day and sends every step, as pressing Send on the sheet does.
    @MainActor
    @discardableResult
    func sendDay(through tracker: WorklogTracker) async throws -> [WorklogStep] {
        let steps = try await sender(tracker).prepare(review())
        try await sender(tracker).send(steps) { sentTime }
        return steps
    }

    /// The stored pushes, each as `key worklogID sent/tracked failure`, with `-` for none and `?` while unknown.
    func pushLines() throws -> [String] {
        try context.fetch(FetchDescriptor<WorklogPush>(sortBy: [SortDescriptor(\.issueKey)])).map { push in
            let id = push.isOutcomeUnknown ? "?" : push.worklogID ?? "-"
            let numbers = "\(push.sentSeconds / 60)/\(push.trackedSeconds / 60)"
            return "\(push.issueKey) \(id) \(numbers) \(push.failure.map { "\($0)" } ?? "-")"
        }
    }

    /// The stored push of `key`.
    func push(_ key: String) throws -> WorklogPush {
        try #require(try context.fetch(FetchDescriptor<WorklogPush>()).first { $0.issueKey == key })
    }

    /// A push for nine's day on Web shop's `key` through Web shop's account, sent as worklog `id`
    /// with `minutes` and `comment`, started at `start`, as sending would have stored it.
    @discardableResult
    func sentPush(
        _ key: String, id: String?, minutes: Int, comment: String = "", start: Date = nine, isUnknown: Bool = false,
    ) throws -> WorklogPush {
        let push = WorklogPush(
            day: prague.startOfDay(for: nine), projectID: webShop.id, issueKey: key, trackerAccountID: issues.jira.id,
        )
        push.worklogID = id
        push.sentSeconds = minutes * 60
        push.sentComment = comment
        push.sentStart = start
        push.trackedSeconds = minutes * 60
        push.isOutcomeUnknown = isUnknown
        push.sentAt = isUnknown ? nil : sentTime
        context.insert(push)
        try context.save()
        return push
    }
}

/// Each row of `review` as `key state action`, with `-` for no issue and no action.
func stateLines(_ review: TimeReview) -> [String] {
    review.rows.map { row in
        let state = if case let .failed(failure) = row.worklogState {
            "failed(\(failure.rawValue))"
        } else {
            "\(row.worklogState)"
        }
        return "\(row.issue?.key ?? "-") \(state) \(row.pendingAction.map { "\($0)" } ?? "-")"
    }
}

extension IssueTracking {
    /// The worklog that adding `draft` made, whoever holds it.
    func worklog(matching draft: WorklogDraft, on issueKey: String) async throws -> Worklog? {
        try await worklog(matching: draft, on: issueKey, besides: [])
    }
}
