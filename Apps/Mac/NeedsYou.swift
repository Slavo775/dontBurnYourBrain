import DontBurnCore
import Foundation
import Observation

/// The agent sessions that wait for the user, for the menu bar item's badge,
/// the compact panel's strip and the right-click menu, and the alerts when a
/// session starts waiting or its turn finishes.
///
/// It looks at the sessions after each hook event and each Focus, when the
/// panel or the menu opens, once more when a turn that stopped is due to
/// read as finished, and at the menu bar item's redraw while a session
/// waits, so no timer of its own runs while nothing is coming. The sessions
/// there at launch raise no alert for a state they already had. Without the
/// hook, without sessions or without a bundle
/// identifier nothing waits, so nothing shows. With the sample data or a
/// fixed time it shows the waiting sessions and gives no alert. Which
/// sessions alert is ``SessionChange``'s rule.
@MainActor
@Observable
final class NeedsYou {
    /// The waiting sessions' rows, oldest first, in every workspace and in none.
    private(set) var rows: [SessionList.Row] = [] {
        didSet {
            if rows.count != oldValue.count {
                onCountChange?()
            }
        }
    }

    /// Called when the number of waiting sessions changes.
    @ObservationIgnored var onCountChange: (() -> Void)?

    /// The sessions it looks at.
    let column: SessionColumn
    /// The sounds and the notifications, or `nil` for none.
    private let alerts: AlertCenter?
    /// The sessions at the last look, and when it was.
    @ObservationIgnored private var lastSessions: [AgentSession]
    @ObservationIgnored private var lastLook: Date
    /// The look due when a stopped turn reads as finished.
    @ObservationIgnored private var timer: Timer?

    /// The waiting sessions of `column`'s monitor, alerting through
    /// `alerts`. With no alert when it is `nil`, when the column's time is
    /// fixed, and for the sample sessions, which post no notification and
    /// play no sound.
    init(column: SessionColumn, alerts: AlertCenter?) {
        self.column = column
        self.alerts = column.fixedTime == nil && column.monitor?.isSample == false ? alerts : nil
        lastSessions = column.monitor?.currentSessions() ?? []
        // Read as they were saved, so a turn that stopped just before the launch raises no alert after it.
        lastLook = .distantFuture
        column.onChange = { [weak self] in self?.look() }
        self.alerts?.onFocus = { [weak self] id in self?.focus(id) }
        rows = Self.waitingRows(in: list(of: lastSessions, at: column.fixedTime ?? .now, lookingUp: true))
    }

    /// Whether a Focus runs. One runs at a time.
    var isFocusing: Bool {
        column.focusing != nil
    }

    /// Brings the tab of the session `id` forward, as its row's Focus does.
    func focus(_ id: AgentSession.ID) {
        column.focus(id)
    }

    /// Looks at the sessions again: updates the waiting ones, alerts about
    /// those that started waiting or finished since the last look, and sets
    /// the next look. With `lookingUp`, as when the panel opens, the projects
    /// are looked up again, so a project changed in Settings counts.
    func look(lookingUp: Bool = false) {
        let now = column.fixedTime ?? .now
        let sessions = column.monitor?.currentSessions() ?? []
        let change = SessionChange(from: lastSessions, at: lastLook, to: sessions, at: now)
        lastSessions = sessions
        lastLook = now
        let waiting = sessions.filter { $0.state(at: now) == .waitingForYou }.map(\.id)
        // Only when there is someone new to name, since an event comes with every tool.
        let isNew = waiting != rows.map(\.id) || !change.finished.isEmpty
        let all = list(of: sessions, at: now, lookingUp: lookingUp || isNew)
        let new = Self.waitingRows(in: all)
        if new != rows {
            rows = new
        }
        if let alerts {
            announce(change, rows: all.sections.flatMap(\.rows), with: alerts)
        }
        lookAgain(at: change.nextLook)
    }

    /// Looks again while a session waits, so one whose `claude` process is
    /// gone without a `SessionEnd` leaves the badge. Otherwise it does
    /// nothing, so no process is asked about.
    func lookWhileWaiting() {
        guard !rows.isEmpty else { return }
        look()
    }

    /// The list of `sessions` at `now` under All.
    private func list(of sessions: [AgentSession], at now: Date, lookingUp: Bool) -> SessionList {
        if lookingUp {
            column.lookUpProjects()
        }
        return SessionList(sessions: sessions, automationDenied: column.terminalFocus.denied, at: now) {
            column.sessionProjects[$0.id]
        }
    }

    private static func waitingRows(in list: SessionList) -> [SessionList.Row] {
        list.sections.first { $0.group == .needsYou }?.rows ?? []
    }

    /// Takes the notifications of the sessions that wait no longer away, and
    /// plays one sound and shows a notification per session for each kind.
    private func announce(_ change: SessionChange, rows: [SessionList.Row], with alerts: AlertCenter) {
        alerts.withdrawWaiting(change.stoppedWaiting)
        let byID = Dictionary(rows.map { ($0.id, $0) }) { first, _ in first }
        let kinds: [(AlertKind, [AgentSession.ID])] = [
            (.sessionWaiting, change.startedWaiting), (.sessionFinished, change.finished),
        ]
        for (kind, ids) in kinds where !ids.isEmpty {
            alerts.play(kind)
            for row in ids.compactMap({ byID[$0] }) {
                alerts.notify(kind, about: row)
            }
        }
    }

    private func lookAgain(at date: Date?) {
        timer?.invalidate()
        timer = nil
        guard column.fixedTime == nil, let date else { return }
        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        // Common modes, so it fires while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

#if DEBUG
extension NeedsYou {
    /// The waiting sessions of the sample sessions in `scenario`, for previews.
    static func preview(_ scenario: SessionScenario) -> NeedsYou {
        NeedsYou(column: .preview(scenario), alerts: nil)
    }
}
#endif
