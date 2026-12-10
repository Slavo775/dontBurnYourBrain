import DontBurnCore
import SwiftUI

// Logging hours from the day view: the line under the day's heading, each
// entry's "Log to KEY…" and its "logged" mark. Each only opens Time review
// on the day, whole or narrowed to the entry's row, where a worklog is
// sent as always. With no tracker that keeps time there is no review row,
// so none of it shows.

/// The shown day's time review, as the day view asks it, and how to open
/// Time review on that day.
@MainActor
struct DayReview {
    let review: TimeReview
    /// Opens Time review on the day, narrowed to a row, or whole with `nil`.
    let open: (TimeReview.RowID?) -> Void

    /// What the review offers `item`: an entry's row with an issue, or `nil`
    /// for none, as for a meeting and the running block, which are no entries.
    func entryLog(for item: DayTimeline.Item) -> TimeReview.EntryLog? {
        guard case let .entry(entry) = item.kind else { return nil }
        return review.entryLog(for: entry.entry)
    }

    /// "Log to ACM-412…", which opens Time review narrowed to the row of `log`.
    func logButton(_ log: TimeReview.EntryLog) -> some View {
        Button("Log to \(log.issueKey)…") { open(log.row) }
    }
}

extension EnvironmentValues {
    /// The shown day's review, or `nil` with no tracker or for a later day.
    @Entry var dayReview: DayReview?
}

extension View {
    /// A context menu with "Log to KEY…" for `log` from `review`, or no menu
    /// at all, so a menu around it still shows.
    @ViewBuilder
    func logMenu(_ log: TimeReview.EntryLog?, from review: DayReview?) -> some View {
        if let log, let review {
            contextMenu { review.logButton(log) }
        } else {
            self
        }
    }
}

/// The line under the day's heading: what the day's review waits for, then
/// "Review…", which opens it, also with ⇧⌘L. Plain, after the prototype's
/// chips: amber for time to send, muted otherwise.
struct DayReviewLine: View {
    let line: TimeReview.DayLine
    let open: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            status
            Button("Review…", action: open)
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .help(Text("Review this day's time"))
                .accessibilityLabel(Text("Review this day's time"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var status: some View {
        switch line {
        case let .toSend(time):
            Text("\(MenuBarLabel.hoursAndMinutes(time)) to send")
                .foregroundStyle(Color.warn)
                .monospacedDigit()
                // VoiceOver reads "4:45" as a time of day.
                .accessibilityLabel(Text("\(spokenTime(time)) to send"))
        case let .toChange(count):
            Text("\(count) changes to send")
                .foregroundStyle(Color.warn)
        case .logged:
            Text("Logged")
                .foregroundStyle(Color.muted)
        case .open:
            EmptyView()
        }
    }
}

/// An entry's "logged" mark, after the prototype's `m-chip ok`: its row is
/// in the tracker as it is here.
struct LoggedMark: View {
    var body: some View {
        Text("logged")
            .foregroundStyle(Color.good)
            .fixedSize()
            // The item's own label says ", logged".
            .accessibilityHidden(true)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 0) {
        DayReviewLine(line: .toSend(4 * 3600 + 45 * 60)) {}
        DayReviewLine(line: .toChange(1)) {}
        DayReviewLine(line: .logged) {}
        DayReviewLine(line: .open) {}
        LoggedMark()
            .padding(.horizontal, 20)
    }
    .padding(.vertical, 20)
    .frame(width: 400)
}
