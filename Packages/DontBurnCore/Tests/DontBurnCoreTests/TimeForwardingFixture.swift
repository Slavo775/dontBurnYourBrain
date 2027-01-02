@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

/// Web shop's site in Jira, as the Tasks app names one it sends time to.
let acmeHost = "acme.example"

/// Card #285's desk: card #280's, with Web shop's time going to the Tasks
/// app, which says where it sends it on to. Nothing reaches the network.
@MainActor
final class ForwardDesk {
    let copy: CopyDesk
    let jira = WorklogTracker()
    /// Whether "Write time by itself" is on.
    var writesTime = true
    /// Whether the Tasks app is on this Mac.
    var isInstalled = true
    /// What the app keeps of it for the next launch.
    private(set) var kept: Data?
    private(set) lazy var forwarding = launched()

    init(copies: Bool = true, logs: String? = nil) throws {
        copy = try CopyDesk(copies: copies)
        sends(to: logs)
    }

    var context: ModelContext {
        copy.desk.context
    }

    var webShop: Project {
        copy.webShop
    }

    /// Has the Tasks app send Acme web's time to `logs`, as he sets it there.
    func sends(to logs: String?) {
        copy.app.change { $0.projects[0].logs = logs }
    }

    /// Starts the app again, with what it kept.
    func restart() {
        forwarding = launched()
    }

    private func launched() -> TimeForwarding {
        TimeForwarding(kept: kept, keep: { [weak self] in self?.kept = $0 }, writesTime: { [weak self] in
            self?.writesTime == true
        })
    }

    private func tracker(for account: TrackerAccount) throws -> any IssueTracking {
        guard account.kind == .tasksApp else { return jira }
        guard isInstalled else { throw TasksAppError.notInstalled }
        return try copy.app.tracker()
    }

    func sender() -> WorklogSender {
        WorklogSender(context: context, timeZone: prague.timeZone, forwarding: forwarding) { [self] in
            try tracker(for: $0)
        }
    }

    /// Asks where the time is sent, as opening the window does.
    func ask() async throws {
        try await forwarding.ask(in: context) { try tracker(for: $0) }
    }

    /// The review of the day of `day`, as Time review reads it.
    func review(_ day: Date = nine) throws -> TimeReview {
        try TimeReview(
            day: day, in: context, now: at(600), calendar: prague,
            keepsTime: { $0.kind.capabilities.contains(.keepTime) },
            forward: { try forwarding.forward(of: $0, on: $1, in: context) },
        )
    }

    /// The row of `key` in the review of `day`.
    func row(_ key: String = "ACM-412", _ day: Date = nine) throws -> TimeReview.Row {
        try #require(try review(day).rows.first { $0.issue?.key == key })
    }

    /// The day's review as one that knows of no sending from elsewhere, so the sender alone has to hold back.
    func unawareReview(_ day: Date = nine) throws -> TimeReview {
        try copy.desk.review(day: day)
    }

    /// Prepares `review` and sends every step, as Send and then Send on the sheet do.
    @discardableResult
    func send(_ review: TimeReview) async throws -> [WorklogStep] {
        let steps = try await sender().prepare(review)
        try await sender().send(steps) { sentTime }
        return steps
    }

    /// The calls that change a worklog in Jira, in order.
    var writes: [String] {
        jira.calls("add", "update", "remove")
    }
}

/// The stand-in, which does `meanwhile` once it has its first answer about
/// the projects, and before it gives it.
final class LateTasksApp: TasksAppCalling {
    private let app: StandInTasksApp
    private let meanwhile: Mutex<(@Sendable () async throws -> Void)?>

    init(_ app: StandInTasksApp, meanwhile: @escaping @Sendable () async throws -> Void) {
        self.app = app
        self.meanwhile = Mutex(meanwhile)
    }

    func answer(to call: Data) async throws -> Data {
        let answer = try await app.answer(to: call)
        guard try JSONDecoder().decode(StandInCall.self, from: call).operation == "projects" else { return answer }
        let next = meanwhile.withLock { work in
            defer { work = nil }
            return work
        }
        try await next?()
        return answer
    }
}
