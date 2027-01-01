#if DEBUG
import DontBurnCore
import Foundation
import Security

/// The sample trackers of a launch, ``SampleData/tracker(for:)``, one per
/// kind, so the worklogs one keeps last as long as the sample data. Nothing
/// they answer comes from the network.
@MainActor
final class SampleTrackers: SampleTracking {
    /// What they do with every request, or `nil` to answer it.
    private let state: SampleTrackerState?
    private var kept: [TrackerKind: any IssueTracking] = [:]

    /// With `state`, from `-DontBurnTrackerState failing`, `loading` or
    /// `refused`, every tracker fails every request, or answers none, or
    /// fails to be made, as a denied Keychain read does.
    init(state: SampleTrackerState? = nil) {
        self.state = state
    }

    var tasksApp: (address: String, projects: [TrackerScope]) {
        (SampleData.tasksAppAddress, SampleData.tasksAppProjects)
    }

    func tracker(of kind: TrackerKind) throws -> any IssueTracking {
        guard state != .refused else { throw SecretStoreError.keychain(errSecAuthFailed) }
        let sample = kept[kind] ?? SampleData.tracker(for: kind)
        kept[kind] = sample
        return state.map { StalledSampleTracker(state: $0, capabilities: sample.capabilities) } ?? sample
    }

    func newJiraTracker() -> any IssueTracking {
        SampleIssueTracker()
    }
}

/// A sample tracker that fails every request as an unreachable one does, or
/// answers none, for `-DontBurnTrackerState`, so a check sees a tracker that
/// is down or slow with the sample data.
private struct StalledSampleTracker: IssueTracking {
    let state: SampleTrackerState
    let capabilities: Set<TrackerCapability>

    func checkSignIn() async throws {
        try await answer() as Void
    }

    func scopes() async throws -> [TrackerScope] {
        try await answer()
    }

    func myIssues() async throws -> [Issue] {
        try await answer()
    }

    func search(_: String) async throws -> [Issue] {
        try await answer()
    }

    func issue(for _: String) async throws -> Issue? {
        try await answer()
    }

    func addWorklog(_: WorklogDraft, to _: String) async throws -> Worklog {
        try await answer()
    }

    func updateWorklog(_: String, on _: String, seconds _: Int, comment _: String) async throws -> Worklog {
        try await answer()
    }

    func removeWorklog(_: String, from _: String) async throws {
        try await answer() as Void
    }

    func worklog(_: String, on _: String) async throws -> Worklog? {
        try await answer()
    }

    func worklog(matching _: WorklogDraft, on _: String, besides _: Set<String>) async throws -> Worklog? {
        try await answer()
    }

    /// Fails at once, or, loading, only once a day has passed, unless the
    /// request is cancelled first, as when the picker or the panel closes.
    private func answer<Value>() async throws -> Value {
        if state == .loading {
            // Stands in for a tracker that never answers. Cancelling the
            // request ends the wait, so nothing is blocked.
            try await Task.sleep(for: .seconds(24 * 60 * 60))
        }
        throw IssueTrackerError.unreachable
    }
}
#endif
