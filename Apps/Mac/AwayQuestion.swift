import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The question about time away from the Mac, while it waits for an answer.
///
/// On a return after time away that a block counted as work, it notifies,
/// when notifications are allowed, and the question waits in the panel. It
/// never opens the panel. A second time away before the answer widens the
/// question. It lives in memory only, so a quit drops it, and the time counts
/// as worked. The countdown answers it and drops it when he acts on the timer.
@MainActor
@Observable
final class AwayQuestion {
    /// The time away that waits for an answer, or `nil`.
    private(set) var timeAway: TimeAway?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let settings: AwaySettings
    @ObservationIgnored private let alerts: AlertCenter?
    @ObservationIgnored private var watcher: AwayWatcher?
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "away")

    /// A question over the store in `context`, as `settings` say, with
    /// `timeAway` waiting from the start, as in a scenario. Without
    /// `idleTime` it never notices time away by itself.
    init(
        context: ModelContext,
        settings: AwaySettings,
        alerts: AlertCenter?,
        idleTime: (any IdleTimeReading)?,
        timeAway: TimeAway?,
    ) {
        self.context = context
        self.settings = settings
        self.alerts = alerts
        self.timeAway = timeAway
        guard let idleTime else { return }
        let watcher = AwayWatcher(idleTime: idleTime, threshold: settings.threshold)
        watcher.onReturn = { [weak self] in self?.ask(since: $0, returnedAt: $1) }
        self.watcher = watcher
    }

    /// Follows the timer's `state` and the settings: time away is noticed
    /// while working, after the threshold as it stands now, a sleep counts
    /// while a block runs, and nothing is asked while the switch is off.
    func follow(_ state: TimerState) {
        if !settings.asks {
            drop()
        }
        watcher?.threshold = settings.threshold
        watcher?.isBlockRunning = settings.asks && state.hasBlock
        watcher?.isWatching = settings.asks && state == .working
    }

    /// Looks for a return from time away now, so its question is asked
    /// before a planned block starts by itself at that return.
    func lookForReturn() {
        watcher?.lookNow()
    }

    /// Drops the question, so the time away counts as worked.
    func drop() {
        guard timeAway != nil else { return }
        timeAway = nil
        alerts?.withdrawAway()
    }

    private func ask(since lastInput: Date, returnedAt returned: Date) {
        guard settings.asks else { return }
        do {
            guard let away = try TimerEngine(context: context)
                .timeAway(since: lastInput, returnedAt: returned, threshold: settings.threshold)
            else { return }
            let question = timeAway?.widened(by: away) ?? away
            timeAway = question
            log.info("Asking about \(question.minutes) min away")
            alerts?.notifyAway(minutes: question.minutes)
        } catch {
            log.error("Could not read the time away: \(error.localizedDescription)")
        }
    }
}
