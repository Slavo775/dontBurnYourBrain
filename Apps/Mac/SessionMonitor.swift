import AppKit
import DontBurnCore
import os

/// The agent sessions on this Mac, kept up to date from the hook tool's
/// events, and the end of the hook channel that hands the tool's `run` and
/// `status` requests on to ``onRequest``.
///
/// Without the hook installed no event comes, so the store stays empty and
/// nothing else changes. A channel that cannot be opened is logged, and the
/// app runs on without sessions and without commands from outside.
@MainActor
final class SessionMonitor {
    /// The events the hook is installed for and the issue command's report,
    /// the only names the log shows. A report's key, title and address never go to the log.
    private static let knownEventNames = Set(HookEvent.handledNames + [HookEvent.issueReportName])

    /// Called after each event that was received, with the event.
    var onEvent: ((HookEvent) -> Void)?
    /// Answers a request of the hook tool's `run` or `status` command, with
    /// the answer to send back. Without it a request gets no answer.
    var onRequest: ((Data) -> Data)?

    /// Whether these are the sample sessions, which no event joins.
    let isSample: Bool

    /// The sessions as their events left them.
    private var store: SessionStore

    /// The folder of ``SessionStore/fileName``, or `nil` to keep the sessions
    /// in memory only, as with the sample data.
    private let directory: URL?
    /// The channel, or `nil` for none.
    private let receiver: (any HookMessageReceiving)?
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions")

    /// Loads the sessions saved in `directory`, if any, and drops those whose
    /// `claude` process is gone. Receives nothing until ``start()``.
    init(directory: URL, receiver: any HookMessageReceiving) {
        self.directory = directory
        self.receiver = receiver
        isSample = false
        store = SessionStore.load(in: directory)
        prune()
    }

    /// The sample sessions in `sample`, in memory, which no real session ever
    /// joins. `receiver`, when given, takes only the requests of the hook
    /// tool's `run` and `status` commands, so they can be tried on the sample data.
    init(sample: SessionStore, receiver: (any HookMessageReceiving)? = nil) {
        directory = nil
        self.receiver = receiver
        isSample = true
        store = sample
    }

    /// Opens the channel, and closes and removes it when the app quits.
    func start() {
        guard let receiver else { return }
        do {
            try receiver.start { [weak self] message, arrival, sender in
                self?.receive(message, at: arrival, from: sender)
            }
        } catch {
            log.error("The hook channel could not be opened: \(String(describing: error), privacy: .public)")
            // Without events the saved sessions would keep their last state for ever. The file stays.
            if !isSample {
                store = SessionStore()
            }
            return
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.receiver?.stop() }
        }
    }

    /// The sessions that are there now, oldest first, without those that
    /// ended and those whose `claude` process is gone.
    func currentSessions() -> [AgentSession] {
        prune()
        return store.sessions
    }

    /// Drops the session `id`, as when Focus found its tab gone. Its next
    /// event brings it back.
    func forget(_ id: AgentSession.ID) {
        store.forget(id)
        save()
    }

    /// Makes `issue`, which the owner chose, the current issue of the session `id`.
    func choose(_ issue: Issue, for id: AgentSession.ID) {
        store.choose(issue, for: id)
        save()
    }

    /// Takes the current issue of the session `id` off, as the owner asked.
    func clearIssue(of id: AgentSession.ID) {
        store.clearIssue(of: id)
        save()
    }

    /// Takes `answer`, the tracker's answer about the current issue of the
    /// session `id`, while that issue still has the key it was asked about.
    func takeLookUp(_ answer: SessionIssue, for id: AgentSession.ID) {
        let before = store
        store.takeLookUp(answer, for: id)
        if store != before {
            save()
        }
    }

    private func receive(_ message: Data, at arrival: Date, from sender: UnixSocketAddress?) {
        // Only the tool's `run` and `status` commands send from an address of their own, and wait there.
        if let sender {
            if let answer = onRequest?(message) {
                receiver?.reply(answer, to: sender)
            }
            return
        }
        guard !isSample else { return }
        let before = store
        let event: HookEvent
        do {
            event = try store.receive(message, at: arrival)
        } catch {
            log.error("Refused a hook message: \(String(describing: error), privacy: .public)")
            return
        }
        // The name comes from outside the app, so only one of Claude Code's own goes to the log as it is.
        let name = Self.knownEventNames.contains(event.name) ? event.name : "an unknown event"
        log.info("Received \(name, privacy: .public)")
        prune()
        // A tool's end outside a wait changes nothing, and comes with every tool.
        if store != before {
            save()
        }
        onEvent?(event)
    }

    private func save() {
        guard let directory else { return }
        do {
            // The file never holds more than a load reads. Dropping what does
            // not fit here too keeps the sessions in memory the ones saved.
            try store.fitFile()
            try store.save(in: directory)
        } catch {
            // The error's description holds the path, so only its code is logged.
            log.error("The sessions could not be saved, error \((error as NSError).code)")
        }
    }

    private func prune() {
        // The sample sessions have no process to ask about.
        guard !isSample else { return }
        store.prune(keepingAlive: Self.isAlive)
    }

    /// Whether the session's `claude` process still runs.
    ///
    /// ponytail: a process ID the system has given to a new process since
    /// counts as alive, until that one ends too. Compare the process's start
    /// time from `sysctl` with the session's first event when that matters.
    private static func isAlive(_ session: AgentSession) -> Bool {
        // A signal of 0 only asks whether the process exists. EPERM: it does, under another user.
        session.processID > 0 && (kill(session.processID, 0) == 0 || errno == EPERM)
    }
}
