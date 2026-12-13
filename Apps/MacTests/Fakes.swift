import DontBurnCore
import Foundation
import Synchronization
import Testing

/// The sample sessions, as the hook tool sends their `SessionStart`: Acme in
/// an iTerm2 tab, Globex and Personal each in a Terminal tab. The process IDs
/// are made up, and no test asks the system about them.
enum Sample {
    static let acme = "00000000-0000-4000-8000-000000000001"
    static let globex = "00000000-0000-4000-8000-000000000002"
    static let personal = "00000000-0000-4000-8000-000000000003"
    /// Every session, oldest first.
    static let all = [acme, globex, personal]
    static let start = Date(timeIntervalSince1970: 1_768_466_490)

    static func store() throws -> SessionStore {
        var store = SessionStore()
        try store.apply(event(acme, folder: "acme-web", processID: 30001, tty: "ttys003", environment: [
            "__CFBundleIdentifier": "com.googlecode.iterm2",
            "ITERM_SESSION_ID": "w0t1p0:11111111-2222-4333-8444-555555555555",
        ]), at: start)
        try store.apply(event(globex, folder: "globex-api", processID: 30002, tty: "ttys004", environment: [
            "__CFBundleIdentifier": "com.apple.Terminal",
        ]), at: start)
        try store.apply(event(personal, folder: "reading-notes", processID: 30003, tty: "ttys005", environment: [
            "__CFBundleIdentifier": "com.apple.Terminal",
        ]), at: start)
        return store
    }

    /// The Globex session, in a Terminal tab on `ttys004`.
    static func globexSession() throws -> AgentSession {
        try #require(store().sessions.first { $0.id == globex })
    }

    private static func event(
        _ id: String, folder: String, processID: Int32, tty: String, environment: [String: String],
    ) throws -> HookEvent {
        try HookEvent.decode(JSONSerialization.data(withJSONObject: [
            "hook_event_name": "SessionStart", "session_id": id, "cwd": "/code/\(folder)",
            "claude_pid": processID, "tty": tty, "env": environment,
        ]))
    }
}

/// Gives each call the next of its answers, the last one again once they run
/// out, and counts the calls. Sendable, so a fake called off the main actor
/// can hold one.
final class Answers<Answer: Sendable>: Sendable {
    private let state: Mutex<(left: [Answer], calls: Int)>

    init(_ answers: [Answer]) {
        state = Mutex((left: answers, calls: 0))
    }

    func next() -> Answer {
        state.withLock { state in
            state.calls += 1
            return state.left.count > 1 ? state.left.removeFirst() : state.left[0]
        }
    }

    var calls: Int {
        state.withLock { $0.calls }
    }
}

/// Keeps a Focus running until the test releases it.
final class Hold: Sendable {
    private let entered = AsyncStream<Void>.makeStream()
    private let released = AsyncStream<Void>.makeStream()

    /// Says that a Focus is in, then waits for ``release()``.
    func wait() async {
        entered.continuation.yield()
        for await _ in released.stream {}
    }

    /// Returns once a Focus is in.
    func entry() async {
        for await _ in entered.stream {
            return
        }
    }

    /// Lets the Focus that waits go on, and every later one.
    func release() {
        released.continuation.finish()
    }
}

/// A terminal that sends nothing: each Focus gets the next of `outcomes`,
/// and with a `hold`, waits until the test releases it.
struct FakeTerminal: TerminalFocusing {
    let terminal: TerminalApp
    let outcomes: Answers<FocusOutcome>
    var hold: Hold?

    func focus(_: AgentSession) async -> FocusOutcome {
        let outcome = outcomes.next()
        await hold?.wait()
        return outcome
    }
}

/// The column of the sample sessions, frozen at ``Sample/start``, not shown
/// yet. Acme's Focus gets `iTerm2`'s answers, held by `hold` when given, and
/// Globex's and Personal's get `terminal`'s. Every terminal reads as allowed,
/// and the screen as unlocked.
@MainActor
func sampleColumn(
    iTerm2: Answers<FocusOutcome> = Answers([.focused]),
    terminal: Answers<FocusOutcome> = Answers([.focused]),
    holding hold: Hold? = nil,
) throws -> SessionColumn {
    let focus = TerminalFocus(
        isSample: false,
        adapters: [
            FakeTerminal(terminal: .iTerm2, outcomes: iTerm2, hold: hold),
            FakeTerminal(terminal: .terminal, outcomes: terminal),
        ],
        readPermission: { _ in .allowed },
        isScreenLocked: { false },
    )
    return try SessionColumn(
        monitor: SessionMonitor(sample: Sample.store()), focus: focus,
        container: nil, localContainer: nil, fixedTime: Sample.start,
    ) { [] }
}

extension SessionColumn {
    /// Presses Focus on the row `id`, and returns once the column has followed
    /// what came of it. Only for a Focus that runs: one that is ignored never
    /// calls `onChange`, so this fails at the time limit.
    func focusAndWait(_ id: AgentSession.ID, sourceLocation: SourceLocation = #_sourceLocation) async {
        await waitForChange(after: { focus(id) }, sourceLocation: sourceLocation)
    }

    /// Does `action`, and returns once the column calls `onChange` after it,
    /// as when it has followed a Focus. It waits for that call, never for a
    /// time or a count of yields.
    ///
    /// When the test is cancelled first, as its time limit does, it stops
    /// waiting and fails, so a call that never comes fails the test instead
    /// of hanging the run.
    func waitForChange(after action: () -> Void, sourceLocation: SourceLocation = #_sourceLocation) async {
        let (changes, changed) = AsyncStream<Void>.makeStream()
        onChange = { changed.yield() }
        defer { onChange = nil }
        action()
        for await _ in changes {
            return
        }
        Testing.Issue.record("The column never followed it", sourceLocation: sourceLocation)
    }

    /// The row of the session `id`, as listed now.
    func row(_ id: AgentSession.ID) -> SessionList.Row? {
        list.rows.first { $0.id == id }
    }

    /// Moves the column's clock to `seconds` after ``Sample/start``, and has it look again.
    func move(to seconds: TimeInterval) {
        fixedTime = Sample.start.addingTimeInterval(seconds)
        show(list.filter)
    }

    /// The sessions the monitor still keeps.
    var sessionIDs: [AgentSession.ID] {
        monitor?.currentSessions().map(\.id) ?? []
    }
}
