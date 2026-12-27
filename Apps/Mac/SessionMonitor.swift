import AppKit
import DontBurnCore
import Observation
import os

/// The agent sessions on this Mac, kept up to date from the hook tool's events.
///
/// Its channel is open only while a hook can send to it or commands from
/// outside are on, see ``listen(_:)``. While it is closed no event comes, so
/// no session is listed and nothing else changes. A channel that cannot be
/// opened is logged, and the app runs on without sessions and without
/// commands from outside.
///
/// It also keeps what the agents worked on, ``agentTime``, from the same
/// events, for the window's proposals, and whether he wants them, ``proposals``.
@MainActor
@Observable
final class SessionMonitor {
    /// The events the hook is installed for and the issue and topic commands'
    /// reports, the only names the log shows. A report's key, title, address
    /// and topic, and an event's branch, never go to the log.
    private static let knownEventNames = Set(
        HookEvent.handledNames + [HookEvent.issueReportName, HookEvent.topicReportName],
    )

    /// Called after each event that was received, with the event and whether
    /// it changed a session, which the end of a working session's tool does not.
    @ObservationIgnored var onEvent: ((_ event: HookEvent, _ isChange: Bool) -> Void)?
    /// Called after the channel closed, which leaves no session.
    @ObservationIgnored var onClose: (() -> Void)?

    /// Whether these are the sample sessions, which no event joins. Only
    /// with a folder for their agent time do they take the events and
    /// reports of their own sessions.
    let isSample: Bool

    /// What the agents worked on, and the proposals he closed and meetings
    /// he dismissed, as last shown: set when a stretch begins or ends, a
    /// proposal closes, a meeting is dismissed or old time goes, and at most
    /// once a minute while a stretch only goes on, so the window does not
    /// read the proposals again at every tool.
    private(set) var agentTime: AgentTimeLog
    /// Whether the window proposes ``agentTime``, and his own time on top.
    let proposals: ProposalSettings
    /// The identifier of the project whose folder holds a session's folder,
    /// or `nil` for none, so no stretch is kept. Set once the stores are open.
    @ObservationIgnored var project: (AgentSession) -> UUID? = { _ in nil }
    /// Whether the project with an identifier keeps agent time without an
    /// issue. Set once the stores are open. None does until then.
    @ObservationIgnored var keepsTimeWithoutIssue: (UUID) -> Bool = { _ in false }

    /// The sessions as their events left them.
    @ObservationIgnored private var store: SessionStore

    /// The folder of ``SessionStore/fileName`` and ``AgentTimeLog/fileName``,
    /// or `nil` to keep both in memory only, as with the sample data unless
    /// a check gave a folder for their agent time.
    @ObservationIgnored private let directory: URL?
    /// The channel, or `nil` for none.
    @ObservationIgnored private let receiver: (any HookMessageReceiving)?
    /// Whether the channel is open.
    @ObservationIgnored private(set) var isListening = false
    /// Whether the saved sessions are not in ``store``, because the channel was closed.
    @ObservationIgnored private var isEmptied = false
    /// Closes the channel and saves what waits when the app quits, once the channel was open.
    @ObservationIgnored private var quitObserver: (any NSObjectProtocol)?
    /// What the agents worked on up to the latest event, which ``agentTime`` shows from time to time.
    @ObservationIgnored private var recorded: AgentTimeLog
    /// When ``agentTime`` was last shown and saved, or tried to be.
    @ObservationIgnored private var agentTimeSavedAt = Date.distantPast
    /// Old agent time is dropped at most once a minute, however many events come.
    @ObservationIgnored private var dropping = Pace(atMostEvery: 60)
    /// The sessions are saved at most once a second, however many events change them.
    @ObservationIgnored private var saving = Pace(atMostEvery: 1)
    /// Saves the sessions once the second after the last save is over, or `nil` while nothing waits.
    @ObservationIgnored private var waitingSave: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions")

    /// Loads the sessions and the agents' time saved in `directory`, if any,
    /// and drops the sessions whose `claude` process is gone and the agents'
    /// time that grew too old by `now`, as again at each change of day.
    /// Receives nothing until ``start()``. The proposals' settings live in `defaults`.
    init(directory: URL, receiver: any HookMessageReceiving, defaults: UserDefaults = .standard, now: Date = .now) {
        self.directory = directory
        self.receiver = receiver
        proposals = ProposalSettings(defaults: defaults)
        isSample = false
        store = SessionStore.load(in: directory)
        let saved = AgentTimeLog.load(in: directory)
        agentTime = saved
        recorded = saved
        prune()
        // Only a hook event drops old time otherwise, and without the hook none comes.
        dropExpiredAgentTime(at: now)
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dropExpiredAgentTime(at: .now) }
        }
    }

    /// The sample sessions in `sample`, in memory, which no real session ever
    /// joins, with no agent time until ``showSample(_:)``, and the proposals'
    /// settings in memory. `receiver`, when given, is opened and closed with
    /// the app, so the hook channel's requests from the hook tool's `run` and
    /// `status` can be tried on the sample data. Every event it brings is
    /// dropped, unless `agentTimeFolder` names a folder: then the events and
    /// reports of the sample sessions themselves count, and the sessions and
    /// their agent time are saved there, so a check can read what the hook
    /// tool's messages recorded.
    init(sample: SessionStore, receiver: (any HookMessageReceiving)? = nil, agentTimeFolder: URL? = nil) {
        directory = agentTimeFolder
        self.receiver = receiver
        proposals = ProposalSettings(defaults: nil)
        isSample = true
        store = sample
        agentTime = AgentTimeLog()
        recorded = AgentTimeLog()
    }

    /// Shows `agentTime`, the sample agents' time. Only for the sample sessions.
    func showSample(_ agentTime: AgentTimeLog) {
        guard isSample else { return }
        self.agentTime = agentTime
        recorded = agentTime
    }

    /// Opens the channel when `isWanted`, and closes it otherwise. Asked
    /// again with each change of a hook or of the switch for commands from
    /// outside, so a channel that could not be opened is tried again then.
    func listen(_ isWanted: Bool) {
        if isWanted {
            start()
        } else {
            stop()
        }
    }

    /// Opens the channel, and closes and removes it when the app quits. After
    /// a while closed, the saved sessions that still run are back.
    func start() {
        guard let receiver, !isListening else { return }
        do {
            try receiver.start { [weak self] event, arrival in self?.receive(event, at: arrival) }
        } catch {
            log.error("The hook channel could not be opened: \(String(describing: error), privacy: .public)")
            forgetAll()
            return
        }
        isListening = true
        if isEmptied, let directory {
            isEmptied = false
            store = SessionStore.load(in: directory)
            prune()
        }
        quitObserver = quitObserver ?? NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeChannel() }
        }
    }

    /// Closes and removes the channel, and lists no session from then on.
    func stop() {
        closeChannel()
        forgetAll()
        onClose?()
    }

    private func closeChannel() {
        guard isListening else { return }
        isListening = false
        receiver?.stop()
        saveNow()
        saveAgentTime(at: .now)
    }

    /// Takes every session off the list, because no event tells how it goes
    /// on: it would keep its last state for ever. The file stays.
    private func forgetAll() {
        guard !isSample else { return }
        store = SessionStore()
        isEmptied = true
    }

    /// Closes the proposal `id`, which he accepted or dismissed, for good.
    func close(_ id: ProposalID) {
        recorded.close(id)
        saveAgentTime(at: .now)
    }

    /// Closes `proposal`, which he accepted or dismissed, for good, with the
    /// time it held that day, see ``DontBurnCore/AgentTimeLog/close(_:)``.
    func close(_ proposal: ProposedTime.Proposal) {
        recorded.close(proposal)
        saveAgentTime(at: .now)
    }

    /// Dismisses `meeting` in Proposed for good, see
    /// ``DontBurnCore/AgentTimeLog/dismissMeeting(_:on:)``. Saved whether
    /// proposals are on or not, and with no hook too.
    func dismiss(_ meeting: ProposedMeetings.Meeting) {
        recorded.dismissMeeting(meeting.id, on: meeting.day)
        saveAgentTime(at: .now)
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

    private func receive(_ event: HookEvent, at arrival: Date) {
        // One that was on its way when the channel closed is late.
        guard isListening, !isSample || directory != nil else { return }
        let before = store
        // The sample sessions take only their own messages, so no real session joins them.
        guard !isSample || store.sessions.contains(where: {
            $0.id == event.sessionID && $0.processID == event.processID
        }) else { return }
        store.apply(event, at: arrival)
        // The name comes from outside the app, so only one of Claude Code's own goes to the log as it is.
        let name = Self.knownEventNames.contains(event.name) ? event.name : "an unknown event"
        log.info("Received \(name, privacy: .public)")
        // Before the prune, so a session's end still finds it, and ends its stretch then.
        record(event, at: arrival)
        prune()
        // A tool's end outside a wait changes nothing, and comes with every tool.
        let isChange = store != before
        if isChange {
            save()
        }
        onEvent?(event, isChange)
    }

    /// Records `event`, and shows and saves a stretch that began or ended at
    /// once, and one that only went on at most once a minute.
    private func record(_ event: HookEvent, at arrival: Date) {
        // While proposals are off no session is passed in, so the open stretches end and none begins.
        let sessions = proposals.isOn ? store.sessions : []
        let reshaped = recorded.record(
            event, sessions: sessions, at: arrival, dropsExpired: dropping.take(at: arrival),
            project: project, keepsTimeWithoutIssue: keepsTimeWithoutIssue,
        )
        if reshaped || arrival.timeIntervalSince(agentTimeSavedAt) >= 60 {
            saveAgentTime(at: arrival)
        }
    }

    /// Drops the agents' time that grew too old by `now`, and saves that.
    private func dropExpiredAgentTime(at now: Date) {
        recorded.dropExpired(at: now)
        saveAgentTime(at: now)
    }

    /// Shows and saves what was recorded, when it changed since it was last shown.
    private func saveAgentTime(at now: Date) {
        // Set only when it changed, so the window reads it again only then.
        guard recorded != agentTime else { return }
        agentTime = recorded
        // Also when saving fails, so a failing file is tried again only once a minute.
        agentTimeSavedAt = now
        guard let directory else { return }
        do {
            try agentTime.save(in: directory)
        } catch {
            // The error's description holds the path, so only its code is logged.
            log.error("The agents' time could not be saved, error \((error as NSError).code)")
        }
    }

    /// Saves the sessions now, or, less than a second after the last save,
    /// once that second is over, with every change made by then.
    private func save() {
        guard directory != nil, waitingSave == nil else { return }
        let wait = saving.wait(at: .now)
        guard wait > 0 else { return write() }
        waitingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            // By ``saveNow()``, which saved.
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Saves the sessions at once when a save waits, as the app does when it quits.
    func saveNow() {
        guard let waitingSave else { return }
        waitingSave.cancel()
        self.waitingSave = nil
        write()
    }

    private func write() {
        guard let directory else { return }
        _ = saving.take(at: .now)
        do {
            // The file never holds more than a load reads. Dropping what does
            // not fit here too keeps the sessions in memory the ones saved.
            try SessionStore.write(store.fitFile(), in: directory)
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

/// Whether the window proposes the time the agents worked on, and his own
/// time per proposal and day on top, one value for every workspace.
@MainActor
@Observable
final class ProposalSettings {
    static let isOnKey = "proposals.on"
    static let ownMinutesKey = "proposals.ownMinutes"

    /// Whether the window proposes agent time. On until he switches it off.
    var isOn: Bool {
        didSet { defaults?.set(isOn, forKey: Self.isOnKey) }
    }

    /// His own time per proposal and day, in minutes, within ``DontBurnCore/ProposedTime/ownMinutesRange``.
    var ownMinutes: Int {
        didSet { defaults?.set(ownMinutes, forKey: Self.ownMinutesKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults?

    /// The settings kept in `defaults`, or in memory when it is `nil`.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        isOn = defaults?.object(forKey: Self.isOnKey) as? Bool ?? true
        ownMinutes = ProposedTime.ownMinutes(remembered: defaults?.object(forKey: Self.ownMinutesKey) as? Int)
    }
}
