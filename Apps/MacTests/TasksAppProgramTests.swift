import Darwin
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
    private let pipe: FileHandle
    let app: URL
    /// Yields once the script wrote a line to `$0.ready`.
    let ready: AsyncStream<Void>

    /// An app whose program is `script`, or that has none for `nil`. The
    /// script may keep a file named `$0.mark` beside itself, and says with a
    /// line to the pipe `$0.ready` that it got that far.
    init(_ script: String?) throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "TasksAppProgramTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        app = folder.appending(path: "Tasks.app", directoryHint: .isDirectory)
        let program = app.appending(path: TasksApp.programPath, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(
            at: program.deletingLastPathComponent(), withIntermediateDirectories: true,
        )
        try script.map { Data($0.utf8) }?.write(to: program)

        let path = program.path(percentEncoded: false) + ".ready"
        // Open for both, so neither end waits for the other to open it.
        guard mkfifo(path, 0o600) == 0, case let descriptor = open(path, O_RDWR | O_NONBLOCK), descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        pipe = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let (ready, isReady) = AsyncStream<Void>.makeStream()
        self.ready = ready
        pipe.readabilityHandler = { handle in
            handle.readabilityHandler = nil
            isReady.yield()
        }
    }

    func remove() {
        pipe.readabilityHandler = nil
        try? FileManager.default.removeItem(at: folder) // Cleanup only.
    }
}

/// A clock whose sleeps end at once when they are as long as `ending` says,
/// or only the first of these, once `event` came, and otherwise only when
/// they are cancelled or ``endAll()`` is called, so no test waits.
private final class StoppedClock: Clock {
    private struct State {
        var left: Int
        var isOver = false
        var sleeps: [Task<Void, any Error>] = []
    }

    private let ending: ClosedRange<Duration>?
    private let event: AsyncStream<Void>?
    private let state: Mutex<State>

    init(ending: ClosedRange<Duration>?, onceAfter event: AsyncStream<Void>? = nil) {
        self.ending = ending
        self.event = event
        state = Mutex(State(left: event == nil ? .max : 1))
    }

    var now: ContinuousClock.Instant {
        ContinuousClock.now
    }

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: ContinuousClock.Instant, tolerance _: Duration?) async throws {
        let isEnding = ending?.contains(now.duration(to: deadline)) == true && takesOne()
        if isEnding, event == nil {
            return
        }
        let sleep = Task { [event] in
            if isEnding, let event {
                for await _ in event {
                    return
                }
            }
            try await Task.sleep(for: .seconds(24 * 60 * 60))
        }
        let isOver = state.withLock { state in
            state.sleeps.append(sleep)
            return state.isOver
        }
        if isOver {
            sleep.cancel()
        }
        await withTaskCancellationHandler { _ = await sleep.result } onCancel: { sleep.cancel() }
        try Task.checkCancellation()
    }

    /// Ends every sleep, now and from now on, as if its time had passed.
    func endAll() {
        let sleeps = state.withLock { state in
            state.isOver = true
            return state.sleeps
        }
        for sleep in sleeps {
            sleep.cancel()
        }
    }

    /// Whether another sleep may end at once, which it then has.
    private func takesOne() -> Bool {
        state.withLock { state in
            state.left -= 1
            return state.left >= 0
        }
    }
}

/// Answers every line with the script's process ID and the line.
private let echo = #"while IFS= read -r line; do printf '%s %s\n' "$$" "$line"; done"#

/// Runs `body` with the program of a made-up app and what its script says on
/// `$0.ready`, and removes the app after it. Sleeps as long as `ending` end at
/// once, or, `onceReady`, only the first of them, once the script wrote there.
///
/// A wait for an answer does not end when its task is cancelled, so at the
/// time limit the clock ends it, and with it the program.
private func withProgram(
    _ script: String?, folder: String? = nil, limits: TasksAppProgram.Limits = .init(),
    ending: ClosedRange<Duration>? = nil, onceReady: Bool = false,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    _ body: (TasksAppProgram, AsyncStream<Void>) async throws -> Void,
) async throws {
    let made = try MadeUpApp(script)
    defer { made.remove() }
    let app = made.app
    let clock = StoppedClock(ending: ending, onceAfter: onceReady ? made.ready : nil)
    let program = TasksAppProgram(
        folder: folder, appName: "Don't Burn", limits: limits, clock: clock, environment: environment,
    ) { app }
    try await withTaskCancellationHandler { try await body(program, made.ready) } onCancel: { clock.endAll() }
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
        try await withProgram(echo) { program, _ in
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

        try await withProgram(script, folder: "/tmp/acme tasks") { program, _ in
            let said = try await program.said("{}")
            #expect(said == "rpc|--as-app|Don't Burn|/tmp/acme tasks")
        }
    }

    @Test func `what an agent's shell left this app with does not reach the program`() async throws {
        let script = #"read -r line; printf '%s|%s|%s\n' "$CLAUDECODE" "$TASKS_DIR" "$HOME""#
        let environment = [
            "CLAUDECODE": "1", "TASKS_DIR": "/tmp/another", "HOME": "/tmp/home", "PATH": "/usr/bin:/bin",
        ]

        try await withProgram(script, environment: environment) { program, _ in
            let said = try await program.said("{}")
            #expect(said == "||/tmp/home")
        }
    }

    @Test(arguments: [
        ("exit 127", TasksAppError.needsNode), ("exit 1", TasksAppError.tooOld), (nil, TasksAppError.tooOld),
    ])
    func `a program that ends at once says by its status why it can't work here`(
        script: String?, expected: TasksAppError,
    ) async throws {
        try await withProgram(script) { program, _ in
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

        try await withProgram(script) { program, _ in
            let first = try await program.said("one")
            #expect(first == "first")
            await #expect(throws: IssueTrackerError.noAnswer) { try await program.said("two") }
            let next = try await program.said("three")
            #expect(next.hasSuffix(" three"))
        }
    }

    /// Each says once it got as far as the time limit is to find it.
    @Test(arguments: [
        // It read the call and never answers.
        (#"read -r line; echo > "$0.ready"; while read -r line; do :; done"#, 3, IssueTrackerError.noAnswer),
        // It reads nothing, so a call longer than the system holds for it is never sent whole. It ends once the
        // tests are gone, since Xcode ends them at a time limit and nobody is then left to end it.
        (
            #"echo > "$0.ready"; while kill -0 "$PPID"; do sleep 1 < /dev/null > /dev/null; done"#, 1 << 20,
            .unreachable,
        ),
    ])
    func `an answer that takes too long ends the program, and the next call starts another`(
        script: String, length: Int, expected: IssueTrackerError,
    ) async throws {
        // Its last line is only reached when Xcode ended the tests, which then can't remove the folder.
        let script = """
        if [ -e "$0.mark" ]; then \(echo); exit; fi
        : > "$0.mark"
        \(script)
        rm -rf "${0%/Tasks.app/*}"
        """

        try await withProgram(script, ending: .seconds(1) ... .seconds(20), onceReady: true) { program, _ in
            let call = String(repeating: "a", count: length)
            await #expect(throws: expected) { try await program.said(call) }
            let next = try await program.said("two")
            #expect(next.hasSuffix(" two"))
        }
    }

    @Test func `an answer longer than the limit ends the program`() async throws {
        var limits = TasksAppProgram.Limits()
        limits.answerSize = 10

        try await withProgram(echo, limits: limits) { program, _ in
            await #expect(throws: IssueTrackerError.noAnswer) { try await program.said("far too long an answer") }
        }
    }

    @Test func `the program ends once it was idle for long enough`() async throws {
        // It says when it ended, which its idle time brings, and no call comes before that.
        try await withProgram(
            echo + #"; echo > "$0.ready""#, ending: .seconds(30) ... .seconds(90),
        ) { program, ended in
            let first = try await program.said("one")
            for await _ in ended {
                break
            }

            let next = try await program.said("one")
            #expect(next != first)
            #expect(next.hasSuffix(" one"))
        }
    }

    @Test func `a cancelled call that waits for its turn is never sent`() async throws {
        try await withProgram(echo) { program, _ in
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
