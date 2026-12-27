import DontBurnCore
import Foundation
import Observation
import os
import SwiftData

/// The switch "Write time by itself", on the Tasks app's page in Settings,
/// Trackers: the first day whose time the app brings there by itself, or
/// `nil` while the switch is off.
///
/// Kept in this Mac's own defaults as `trackers.writesTimeSince`, so nothing
/// syncs it, or in memory only without them, as for the sample data. A
/// stored value that is no date reads as off.
@MainActor
@Observable
final class WritesTimeSetting {
    static let key = "trackers.writesTimeSince"

    /// The day he switched it on, at its midnight, or `nil` while it is off.
    private(set) var since: Date?

    /// Called after each change, so what is due goes at once.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults?

    /// The switch kept in `defaults`, or in memory when it is `nil`.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        since = defaults?.object(forKey: Self.key) as? Date
    }

    /// Switches it on from the day of `now` on, or off. On again keeps the first day.
    func turn(on isOn: Bool, at now: Date, calendar: Calendar = .current) {
        guard isOn != (since != nil) else { return }
        since = isOn ? calendar.startOfDay(for: now) : nil
        defaults?.set(since, forKey: Self.key)
        onChange?()
    }
}

/// Brings time to the Tasks app by itself while the owner's switch is on, as
/// ``DontBurnCore/WorklogSender/write(_:since:calendar:at:)`` does it: when
/// the app starts, when the switch goes on, and after each save that changes
/// an entry, its issue, a row of Time review or accepted time, whoever made
/// it. Kept for the life of the app.
///
/// It writes a few seconds after the last of several changes, and waits
/// while Time review's sheet asks him or a send runs. What failed stays on
/// its row and is tried again only at the next of these moments, never on a
/// timer. Its own saves are none of them.
@MainActor
final class TimeWriting {
    /// How long it waits after a change, so a drag or a few typed words are one write.
    static let pause = Duration.seconds(3)

    private let context: ModelContext
    private let sender: WorklogSender
    private let setting: WritesTimeSetting
    private let clock: any Clock<Duration>
    private let now: @MainActor () -> Date

    /// Whether something may be left to write.
    private var isDue = false
    /// The days whose rows changed since the last write, for those too long ago to be looked at anyway.
    private var changed: Set<Date> = []
    /// Waits until nothing changed for ``pause``, or `nil` once it did.
    private var pausing: Task<Void, Never>?
    private var observer: (any NSObjectProtocol)?

    /// Follows the store of `context`, which must be the main one, and writes
    /// through `sender` while `setting` is on, with the time `now` gives.
    init(
        context: ModelContext, sender: WorklogSender, setting: WritesTimeSetting,
        clock: any Clock<Duration> = ContinuousClock(), now: @escaping @MainActor () -> Date = { .now },
    ) {
        self.context = context
        self.sender = sender
        self.setting = setting
        self.clock = clock
        self.now = now
        // Before the save, while a deleted entry can still say which day it was on.
        observer = NotificationCenter.default.addObserver(
            forName: ModelContext.willSave, object: context, queue: nil,
        ) { [weak self] _ in
            // The main context saves on the main thread, and tells it there.
            MainActor.assumeIsolated { self?.storeWillSave() }
        }
        sender.onFree = { [weak self] in self?.writeIfDue() }
        setting.onChange = { [weak self] in self?.note([]) }
        note([])
    }

    /// Notes what the save changes, unless it is one of the sender's own or changes no row.
    private func storeWillSave() {
        guard setting.since != nil, !sender.isSaving else { return }
        let models = context.insertedModelsArray + context.changedModelsArray + context.deletedModelsArray
        if let days = TimeReview.days(changedBy: models, now: now(), calendar: .current) {
            note(days)
        }
    }

    /// One of the moments to write at, with the `days` it changed.
    private func note(_ days: Set<Date>) {
        guard setting.since != nil else { return }
        isDue = true
        changed.formUnion(days)
        pausing?.cancel()
        pausing = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.pause)
            // By the next change, which waits anew.
            guard !Task.isCancelled else { return }
            self?.pausing = nil
            self?.writeIfDue()
        }
    }

    /// Writes what is due, once nothing changed for a while and the sender is
    /// free. Until then it stays due, and the sender says when it is free.
    private func writeIfDue() {
        guard isDue, pausing == nil, let since = setting.since, sender.work == nil, !sender.isAsking else { return }
        isDue = false
        let (days, changed) = (daysToWrite(since: since), changed)
        self.changed = []
        // Of its own, so a change that comes meanwhile never cuts it.
        Task {
            do {
                try await sender.write(days, since: since, calendar: .current) { self.now() }
            } catch WorklogSenderError.busy {
                // He pressed Send just before. It is still due, and goes once that is done.
                isDue = true
                self.changed.formUnion(changed)
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                    .error("Could not keep what was written by itself: \(error.localizedDescription)")
            }
        }
    }

    private func daysToWrite(since: Date) -> [Date] {
        TimeReview.daysToWrite(since: since, changed: changed, now: now(), calendar: .current)
    }
}
