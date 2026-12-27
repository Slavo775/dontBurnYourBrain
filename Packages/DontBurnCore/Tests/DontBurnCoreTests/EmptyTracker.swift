import DontBurnCore

// Compiled into the Mac tests too, see `project.yml`, so it tests nothing itself.

/// A stand-in tracker with nothing in it: its sign-in works, and it lists and
/// finds no issue. A fake that takes it on writes only what it answers otherwise.
protocol EmptyTracker: IssueTracking {}

extension EmptyTracker {
    func checkSignIn() async throws {}

    func scopes() async throws -> [TrackerScope] {
        []
    }

    func myIssues() async throws -> [Issue] {
        []
    }

    func search(_: String) async throws -> [Issue] {
        []
    }

    func issue(for _: String) async throws -> Issue? {
        nil
    }
}
