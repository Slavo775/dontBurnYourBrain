import DontBurnCore
import Foundation
import Synchronization
import Testing

// Card #272: the Tasks app's program as a child process. The app here is a
// folder made for one test, and its program a shell script in it, so the
// owner's own app is never looked for, started or asked.

/// A made-up Tasks.app in a temporary folder, whose program is a shell script.
private struct MadeUpApp {
    private let folder: URL
    let app: URL

    /// An app whose program is `script`, or that has none for `nil`. The
    /// script may keep a file named `$0.mark` beside itself.
    init(_ script: String?) throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "TasksAppProgramTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        app = folder.appending(path: "Tasks.app", directoryHint: .isDirectory)
        let program = app.appending(path: TasksApp.programPath, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(
            at: program.deletingLastPathComponent(), withIntermediateDirectories: true,
        )
        try script.map { Data($0.utf8) }?.write(to: program)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder) // Cleanup only.
    }
}

/// A clock whose sleeps end at once when they are as long as `ending` says,
/// or only the first of these with `isOnce`, and otherwise only when they are
/// cancelled, so no test waits.
private final class StoppedClock: Clock {
    private let ending: ClosedRange<Duration>?
    private let left: Mutex<Int>

    init(ending: ClosedRange<Duration>?, isOnce: Bool = false) {
        self.ending = ending
        left = Mutex(isOnce ? 1 : .max)
    }

    var now: ContinuousClock.Instant {
        ContinuousClock.now
    }

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: ContinuousClock.Instant, tolerance _: Duration?) async throws {
        if ending?.contains(now.duration(to: deadline)) == true, takesOne() {
            return
        }
        try await Task.sleep(for: .seconds(24 * 60 * 60))
    }

    /// Whether another sleep may end at once, which it then has.
    private func takesOne() -> Bool {
        left.withLock { left in
            left -= 1
            return left >= 0
        }
    }
}

/// Answers every line with the script's process ID and the line.
private let echo = #"while IFS= read -r line; do printf '%s %s\n' "$$" "$line"; done"#

/// Runs `body` with the program of a made-up app, and removes the app after it.
private func withProgram(
    _ script: String?, folder: String? = nil, limits: TasksAppProgram.Limits = .init(),
    ending: ClosedRange<Duration>? = nil, _ body: (TasksAppProgram) async throws -> Void,
) async throws {
    let made = try MadeUpApp(script)
    defer { made.remove() }
    let app = made.app
    try await body(TasksAppProgram(
        folder: folder, appName: "Don't Burn", limits: limits, clock: StoppedClock(ending: ending),
    ) { app })
}

private extension TasksAppProgram {
    /// The answer to `line`, as text.
    func said(_ line: String) async throws -> String {
        try await String(bytes: answer(to: Data(line.utf8)), encoding: .utf8) ?? ""
    }
}

@Suite(.timeLimit(.minutes(1)))
struct TasksAppProgramTests {
    @Test func `one process answers every call, and calls made at once wait for each other`() async throws {
        try await withProgram(echo) { program in
            let first = try await program.said("one")
            let processID = try #require(first.split(separator: " ").first)

            async let second = program.said("two")
            async let third = program.said("three")

            #expect(first == "\(processID) one")
            #expect(try await [second, third] == ["\(processID) two", "\(processID) three"])
        }
    }

    @Test func `the program is told this app's name and the folder of made-up tasks`() async throws {
        let script = #"read -r line; printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$TASKS_DIR""#

        try await withProgram(script, folder: "/tmp/acme tasks") { program in
            let said = try await program.said("{}")
            #expect(said == "rpc|--as-app|Don't Burn|/tmp/acme tasks")
        }
    }

    @Test func `what an agent's shell left this app with does not reach the program`() async throws {
        let made = try MadeUpApp(#"read -r line; printf '%s|%s|%s\n' "$CLAUDECODE" "$TASKS_DIR" "$HOME""#)
        defer { made.remove() }
        let app = made.app
        let program = TasksAppProgram(
            folder: nil, appName: "Don't Burn", clock: StoppedClock(ending: nil),
            environment: ["CLAUDECODE": "1", "TASKS_DIR": "/tmp/another", "HOME": "/tmp/home", "PATH": "/usr/bin:/bin"],
        ) { app }

        let said = try await program.said("{}")
        #expect(said == "||/tmp/home")
    }

    @Test(arguments: [
        ("exit 127", TasksAppError.needsNode), ("exit 1", TasksAppError.tooOld), (nil, TasksAppError.tooOld),
    ])
    func `a program that ends at once says by its status why it can't work here`(
        script: String?, expected: TasksAppError,
    ) async throws {
        try await withProgram(script) { program in
            await #expect(throws: expected) { try await program.said("{}") }
            // It is asked again at the next call, since the owner may have changed that.
            await #expect(throws: expected) { try await program.said("{}") }
        }
    }

    @Test func `without the app nothing is started`() async {
        let program = TasksAppProgram(folder: nil, appName: "Don't Burn") { nil }

        #expect(!program.isInstalled)
        await #expect(throws: TasksAppError.notInstalled) { try await program.said("{}") }
    }

    @Test func `a program that ends too early leaves the outcome unknown, and the next call works`() async throws {
        // Status 1 after an answer is a crash and no old version.
        let script = """
        if [ -e "$0.mark" ]; then \(echo); fi
        : > "$0.mark"
        read -r line; echo first; read -r line; exit 1
        """

        try await withProgram(script) { program in
            let first = try await program.said("one")
            #expect(first == "first")
            await #expect(throws: IssueTrackerError.noAnswer) { try await program.said("two") }
            let next = try await program.said("three")
            #expect(next.hasSuffix(" three"))
        }
    }

    @Test(arguments: [
        // It read the call and never answers.
        ("read -r line; exec sleep 86400", "one", IssueTrackerError.noAnswer),
        // It reads nothing, so a call longer than the system holds for it is never sent whole.
        ("exec sleep 86400", String(repeating: "a", count: 1 << 20), .unreachable),
    ])
    func `an answer that takes too long ends the program, and the next call starts another`(
        script: String, call: String, expected: IssueTrackerError,
    ) async throws {
        let made = try MadeUpApp("""
        if [ -e "$0.mark" ]; then \(echo); fi
        : > "$0.mark"
        \(script)
        """)
        defer { made.remove() }
        let app = made.app
        let clock = StoppedClock(ending: .seconds(1) ... .seconds(20), isOnce: true)
        let program = TasksAppProgram(folder: nil, appName: "Don't Burn", clock: clock) { app }

        await #expect(throws: expected) { try await program.said(call) }
        let next = try await program.said("two")
        #expect(next.hasSuffix(" two"))
    }

    @Test func `an answer longer than the limit ends the program`() async throws {
        var limits = TasksAppProgram.Limits()
        limits.answerSize = 10

        try await withProgram(echo, limits: limits) { program in
            await #expect(throws: IssueTrackerError.noAnswer) { try await program.said("far too long an answer") }
        }
    }

    @Test func `the program ends once it was idle for long enough`() async throws {
        try await withProgram(echo, ending: .seconds(30) ... .seconds(90)) { program in
            let first = try await program.said("one")

            // Each call is followed by the end of its idle time, which the next call may come before.
            var next = first
            while next == first {
                next = try await program.said("one")
            }

            #expect(next.hasSuffix(" one"))
        }
    }

    @Test func `a cancelled call that waits for its turn is never sent`() async throws {
        try await withProgram(echo) { program in
            let call = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await program.said("never")
            }

            await #expect(throws: CancellationError.self) { try await call.value }
            let next = try await program.said("one")
            #expect(next.hasSuffix(" one"))
        }
    }
}
