import DontBurnCore
import SwiftUI

// Logging hours from the day view: the line under the day's heading, each
// entry's "Log to KEY…" and its "logged" mark, and an added meeting's "Log
// to KEY…" for each row its entries lie in. Each only opens Time review on
// the day, whole or narrowed to one row, where a worklog is sent as always.
// With no tracker that keeps time there is no review row, so none of it shows.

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

/// An added meeting's "Log to KEY…", one for each row of the day's review
/// that its entries lie in, in the order of their first piece, see
/// ``DontBurnCore/TimeReview/meetingLogs(for:)``: in its context menu beside
/// "Remove from tracked time", and as VoiceOver's actions.
@MainActor
struct MeetingLogs {
    let review: DayReview
    let logs: [TimeReview.EntryLog]

    /// What `review` offers the meeting `item`, or `nil` for none, as for
    /// any other item and with no review.
    init?(_ item: DayTimeline.Item, review: DayReview?) {
        guard let review, case let .meeting(meeting) = item.kind else { return nil }
        let logs = review.review.meetingLogs(for: meeting)
        guard !logs.isEmpty else { return nil }
        self.review = review
        self.logs = logs
    }

    /// The menu items, in their order.
    var menuItems: some View {
        ForEach(logs, id: \.row) { review.logButton($0) }
    }

    /// The same, as VoiceOver's actions.
    var actions: some View {
        // SwiftUI hands these actions to the accessibility API last first, so they are written in reverse.
        ForEach(logs.reversed(), id: \.row) { review.logButton($0) }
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

/// The line under the day's heading: what the day's review waits for, as
/// the prototype's chips, amber `m-chip warn` for time or changes to send
/// and muted `m-chip none` once logged, then "Review…", which opens it,
/// also with ⇧⌘L. In step with the heading's 20 pt inset.
struct DayReviewLine: View {
    let line: TimeReview.DayLine
    let open: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            status
            // A text action in the tint, as the heading's "Today", so it reads as one beside the chip.
            Button("Review…", action: open)
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
                .fixedSize()
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .help(Text("Review this day's time"))
                .accessibilityLabel(Text("Review this day's time"))
        }
        .font(.system(size: 12, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var status: some View {
        switch line {
        case let .toSend(time):
            Text("\(MenuBarLabel.hoursAndMinutes(time)) to send")
                .monospacedDigit()
                .chip(Color.warn, on: Color.warnSoft)
                // VoiceOver reads "4:45" as a time of day.
                .accessibilityLabel(Text("\(spokenTime(time)) to send"))
        case let .toChange(count):
            Text("\(count) changes to send")
                .chip(Color.warn, on: Color.warnSoft)
        case .logged:
            Text("Logged")
                .chip(Color.muted, on: Color.sunken)
        case .open:
            EmptyView()
        }
    }
}

/// An entry's "logged" mark, the prototype's `m-chip ok`: its row is in the
/// tracker as it is here. Compact, it fits a timeline item's one line, on
/// the surface color, since the prototype's `ok, soft` all but vanishes on a
/// workspace's tint, Acme's above all.
struct LoggedMark: View {
    var isCompact = false

    var body: some View {
        Text("logged")
            .font(.system(size: isCompact ? 11 : 12, weight: .medium))
            // `ok, soft` is the green at about 14 % on the surface.
            .chip(Color.good, on: isCompact ? Color.surface : Color.good.opacity(0.14), isCompact: isCompact)
            // The item's own label says ", logged".
            .accessibilityHidden(true)
    }

    /// The compact mark on a timeline item's line with the gap before it,
    /// whole or not at all, as the item's status: it gives way after the
    /// detail and before the title, and its gap goes with it.
    static var onTimeline: some View {
        ViewThatFits(in: .horizontal) {
            LoggedMark(isCompact: true)
                .padding(.leading, 8)
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// Time review's bar above the rows, as a day opened it: "Back to" that
/// day, also with ⌘[, and "Show the whole day" while one row shows, also
/// with Escape, or nothing for neither. Their keys work with Keyboard
/// navigation off too. Text actions in the tint, as the day's "Review…",
/// in step with the rows' 28 pt sides. The toolbar has no room for them at
/// the window's narrowest.
struct ReviewOpeningBar: View {
    let back: (day: Date, go: () -> Void)?
    let isNarrowed: Bool
    let showWholeDay: () -> Void

    var body: some View {
        if back != nil || isNarrowed {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                if let back {
                    Button {
                        back.go()
                    } label: {
                        Label(
                            "Back to \(back.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))",
                            systemImage: "chevron.left",
                        )
                    }
                    .keyboardShortcut("[")
                }
                Spacer(minLength: 0)
                if isNarrowed {
                    Button("Show the whole day", action: showWholeDay)
                        .fixedSize()
                        .keyboardShortcut(.cancelAction)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.tint)
            // Whole words at the window's narrowest: "Back to" takes two lines before it is cut.
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 28)
            .padding(.top, 14)
        }
    }
}

extension View {
    /// The prototype's `m-chip`: `ink` on a capsule of `fill`, 9 by 4 pt
    /// around the text, or 7 by 1 pt `isCompact`.
    func chip(_ ink: Color, on fill: Color, isCompact: Bool = false) -> some View {
        padding(.horizontal, isCompact ? 7 : 9)
            .padding(.vertical, isCompact ? 1 : 4)
            .foregroundStyle(ink)
            .background(fill, in: .capsule)
            .fixedSize()
    }
}

#if DEBUG
#Preview {
    VStack(alignment: .leading, spacing: 0) {
        DayReviewLine(line: .toSend(4 * 3600 + 45 * 60)) {}
        DayReviewLine(line: .toChange(1)) {}
        DayReviewLine(line: .logged) {}
        DayReviewLine(line: .open) {}
        HStack {
            LoggedMark()
            LoggedMark(isCompact: true)
        }
        .padding(.horizontal, 20)
        ReviewOpeningBar(back: (Date(timeIntervalSince1970: 1_768_291_200), {}), isNarrowed: true) {}
    }
    .padding(.vertical, 20)
    .frame(width: 391)
}
#endif
