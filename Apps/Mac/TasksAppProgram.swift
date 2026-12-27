import AppKit
import Darwin
import DontBurnCore
import Foundation

/// The Tasks app on this Mac, reached through its program for other apps, see
/// ``DontBurnCore/TasksApp``.
protocol TasksAppReaching: TasksAppCalling {
    /// Whether the app is on this Mac. Asked each time, since it can be
    /// installed or deleted while this app runs.
    var isInstalled: Bool { get }
}

/// The Tasks app's program as a child process.
///
/// It is a command line tool inside Tasks.app that was made for other apps.
/// It opens no window, asks macOS for no permission and talks to nobody but
/// the one who started it. It starts at the first call, answers one call at a
/// time, and ends after a while without one, and when this app quits, because
/// its input closes then.
actor TasksAppProgram: TasksAppReaching {
    /// How long the program may take.
    struct Limits {
        /// How long an answer may take, before the program is ended.
        var answer = Duration.seconds(15)
        /// How long the program is kept without a call.
        var idle = Duration.seconds(60)
        /// The longest answer that is read, in bytes.
        var answerSize = TasksApp.answerLimit
    }

    /// The program while it runs.
    private struct Running {
        let process: Process
        let input: FileHandle
        let output: FileHandle
        let answers: LineInbox
        /// Whether it answered a call, so its end does not mean that it can't work here.
        var hasAnswered = false
    }

    /// The program ended, with this status when it did so by itself.
    private struct Ended: Error {
        let status: Int32?
    }

    /// Where the Tasks app is, or `nil` when it is not on this Mac.
    private let locate: @Sendable () -> URL?
    /// This app's name, under which the Tasks app keeps what it wrote.
    private let appName: String
    /// The folder with tasks it works with, or `nil` for the owner's own.
    private let folder: String?
    /// What this app was started with, see ``programEnvironment``.
    private let environment: [String: String]
    private let limits: Limits
    private let clock: any Clock<Duration>

    private var running: Running?
    /// Ends the program once it was idle for long enough.
    private var idle: Task<Void, Never>?
    private var isBusy = false
    /// The calls waiting for the one that runs, oldest first.
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// The program of the app that `locate` finds, which gets `appName` as
    /// this app's name and works with `folder`, or with the owner's own tasks
    /// for `nil`. It waits on `clock`, and sees what it needs of `environment`.
    init(
        folder: String?, appName: String = Bundle.main.displayName, limits: Limits = Limits(),
        clock: any Clock<Duration> = ContinuousClock(),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        locate: @escaping @Sendable () -> URL? = TasksAppProgram.installedApp,
    ) {
        self.folder = folder
        self.environment = environment
        self.appName = appName
        self.limits = limits
        self.clock = clock
        self.locate = locate
    }

    /// Where the system says the Tasks app is, or `nil` when it knows none.
    static func installedApp() -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: TasksApp.bundleIdentifier)
    }

    nonisolated var isInstalled: Bool {
        locate() != nil
    }

    func answer(to call: Data) async throws -> Data {
        await takeTurn()
        defer { endTurn() }
        try Task.checkCancellation()
        idle?.cancel()
        var program = try running.flatMap { $0.process.isRunning ? $0 : nil } ?? start()
        running = program
        // Without a reader the write fails, and the program's end, below, says why.
        let (input, answers) = (program.input, program.answers)
        async let isSent = Self.write(call + [0x0A], to: input)
        let late = Task { [clock, limits] in
            do {
                try await clock.sleep(for: limits.answer)
            } catch {
                // Cancelled: the answer came in time.
                return
            }
            guard !Task.isCancelled else { return }
            answers.end(because: IssueTrackerError.noAnswer)
        }
        defer { late.cancel() }
        do {
            let line = try await answers.next()
            _ = await isSent
            program.hasAnswered = true
            running = program
            endWhenIdle()
            return line
        } catch {
            stop(atOnce: true)
            throw await Self.reason(for: error, isSent: isSent, hasAnswered: program.hasAnswered)
        }
    }

    // MARK: - Private

    /// Writes `line` to `input` and says whether all of it went. It waits on
    /// a queue of the system, and never here: a program that hangs reads
    /// nothing, and the write of a long call then lasts until that is ended.
    private static func write(_ line: Data, to input: FileHandle) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: (try? input.write(contentsOf: line)) != nil)
            }
        }
    }

    /// What `error`, the end of a wait for an answer, means to the caller. A
    /// program that can't work here ends before its first answer, with a
    /// status that says why.
    private static func reason(for error: any Error, isSent: Bool, hasAnswered: Bool) -> any Error {
        switch (error as? Ended)?.status {
        case 127? where !hasAnswered: TasksAppError.needsNode
        case 1? where !hasAnswered: TasksAppError.tooOld
        default: isSent ? IssueTrackerError.noAnswer : IssueTrackerError.unreachable
        }
    }

    private func start() throws -> Running {
        guard let app = locate() else { throw TasksAppError.notInstalled }
        let program = app.appending(path: TasksApp.programPath, directoryHint: .notDirectory)
            .path(percentEncoded: false)
        // An app without the program is older than the calls.
        guard FileManager.default.fileExists(atPath: program) else { throw TasksAppError.tooOld }
        let process = Process()
        let (input, output) = (Pipe(), Pipe())
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [program, "rpc", "--as-app", appName]
        process.environment = programEnvironment
        process.standardInput = input
        process.standardOutput = output
        // What it says there is for people and may name a path, so nobody reads it.
        process.standardError = FileHandle.nullDevice
        let answers = LineInbox(limit: limits.answerSize)
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                answers.close()
            } else {
                answers.take(chunk)
            }
        }
        process.terminationHandler = { process in
            // A signal's number would read as a status.
            answers.finish(because: Ended(status: process.terminationReason == .exit ? process.terminationStatus : nil))
        }
        // A write to a program that has ended then fails, and does not end this app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do {
            try process.run()
        } catch {
            throw IssueTrackerError.unreachable
        }
        return Running(
            process: process, input: input.fileHandleForWriting, output: output.fileHandleForReading, answers: answers,
        )
    }

    /// What the program sees of the environment this app was started with.
    ///
    /// An agent that installed the app started it from its own shell, and its
    /// variables came along. The program would then take this app for that
    /// agent, whom it refuses the owner's tasks. Nor is any folder but
    /// ``folder`` its to work with.
    private var programEnvironment: [String: String] {
        var environment = environment.filter { !$0.key.hasPrefix("CLAUDE") }
        environment["TASKS_DIR"] = folder
        return environment
    }

    /// Ends the program. It does so by itself once its input closes. One that
    /// may hang is ended `atOnce`, by its process ID, which also ends a write
    /// it never reads.
    private func stop(atOnce: Bool) {
        guard let running else { return }
        self.running = nil
        running.output.readabilityHandler = nil
        if atOnce, running.process.isRunning {
            // Not `terminate()`: a program started from here may have that signal blocked.
            kill(running.process.processIdentifier, SIGKILL)
        }
        // Closed already when the program is gone.
        try? running.input.close()
    }

    private func endWhenIdle() {
        idle = Task { [clock, limits] in
            do {
                try await clock.sleep(for: limits.idle)
            } catch {
                // Cancelled: the program is in use again.
                return
            }
            // A call may have come since the sleep ended.
            guard !Task.isCancelled else { return }
            stop(atOnce: false)
        }
    }

    /// Waits until no other call runs, then counts this one.
    private func takeTurn() async {
        guard isBusy else {
            isBusy = true
            return
        }
        // The call that ends hands its turn over, so it stays busy.
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Ends a call's turn, and hands it to the first one waiting.
    private func endTurn() {
        if waiting.isEmpty {
            isBusy = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}
