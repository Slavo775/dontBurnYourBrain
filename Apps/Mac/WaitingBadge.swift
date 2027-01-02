import DontBurnCore
import SwiftData
import SwiftUI

/// How many of today's rows wait for their tracker, beside "Time review" in
/// the sidebar, or nothing for none. A view of its own, so a save counts them
/// again without the rest of the window.
struct WaitingRowsBadge: View {
    let context: ModelContext
    let trackers: TrackerConnections
    let fixedTime: Date?

    /// The latest save of the store or change of day.
    @State private var changedAt = Date.now

    var body: some View {
        let waiting = waitingCount(at: changedAt)
        // A stack, which is there with no count in it too, so it always follows the saves.
        HStack(spacing: 0) {
            if waiting > 0 {
                WaitingBadge(count: waiting, spoken: Text("\(waiting) waiting"))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            changedAt = .now
        }
        // Foundation posts this at midnight, and on wake when the day changed during sleep.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            changedAt = .now
        }
    }

    /// How many of today's rows wait, as the store stood at `changedAt`.
    private func waitingCount(at _: Date) -> Int {
        // A failed read shows no count, and Time review says why.
        (try? TimeReview.waitingCount(
            in: context, now: fixedTime ?? .now, calendar: .current, writesSince: trackers.writesTime.since,
            keepsTime: { trackers.keepsTime($0) },
            forward: { try trackers.timeForwarding.forward(of: $0, on: $1, in: context) },
        )) ?? 0
    }
}

/// The prototype's count at the end of a sidebar item (`m-count`): amber,
/// as everywhere, for time a tracker keeps but has not received yet, and
/// neutral for anything else.
struct WaitingBadge: View {
    let count: Int
    /// What VoiceOver reads, such as "2 waiting".
    let spoken: Text
    /// Whether the count is time a tracker keeps but has not received yet.
    var isUnsentTime = true

    var body: some View {
        Text(count, format: .number)
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isUnsentTime ? Color.warn : Color.muted)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(isUnsentTime ? Color.warnSoft : Color.line, in: .capsule)
            .accessibilityLabel(spoken)
    }
}
