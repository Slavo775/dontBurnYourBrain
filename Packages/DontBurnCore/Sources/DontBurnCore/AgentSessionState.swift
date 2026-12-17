import Foundation

/// The agent tool a session runs in.
public enum AgentTool: String, Codable, Sendable {
    /// Claude Code.
    case claude
}

/// What an agent session is doing.
public enum AgentSessionState: String, Codable, Sendable {
    /// Started, and no turn has run yet.
    case registered
    /// A turn runs, or the main thread stopped while background work it waits for runs.
    case working
    /// A permission prompt waits for the user.
    case waitingForYou
    /// The last turn ended.
    case finished
    /// The session ended. ``SessionStore/prune(keepingAlive:)`` drops it.
    case gone

    /// The group of the session list that shows this state, or `nil` for
    /// ``gone``, which no group shows.
    public var group: SessionGroup? {
        switch self {
        case .waitingForYou: .needsYou
        case .working: .working
        case .registered, .finished: .idle
        case .gone: nil
        }
    }
}

/// A group of the session list, in the order the list shows them.
public enum SessionGroup: CaseIterable, Sendable {
    /// Sessions waiting for the user.
    case needsYou
    /// Sessions at work.
    case working
    /// Sessions with nothing to do.
    case idle
}
