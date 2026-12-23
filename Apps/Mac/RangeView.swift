import Charts
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// A week or a month: a bar chart and the totals per workspace and project,
/// with previous and next, the range's time off on the chart and in words,
/// and its past days' plans against what happened, when any day compares.
struct RangeView: View {
    let context: ModelContext
    let fixedTime: Date?
    @Binding var range: HistoryRange
    /// The days of the range with time off.
    var timeOff: [DayTimeOff] = []
    /// The days of the range with their meetings and Out of office entries, as read.
    var meetings: [MeetingDay] = []
    let open: (RangeTotals.Bar) -> Void

    /// When the store last saved, so a range that no longer ticks shows each change.
    @State private var savedAt = Date.distantPast
    /// Whose working hours say what is off all day, or `nil` for the standard ones.
    @Environment(Countdown.self) private var countdown: Countdown?
    @Environment(\.isWindowVisible) private var isWindowVisible

    var body: some View {
        // Each minute while the window shows and the range holds now, so today's
        // bar and the totals count up, and once at its end for its last minute.
        // A range that has ended is built once, and again after each save.
        let ticks = isWindowVisible
        TimelineView(SteppedSchedule { ticks ? range.nextRedraw(after: $0) : nil }) { timeline in
            // Read before `fixedTime`, so a save draws a fixed time again too.
            let latest = max(timeline.date, savedAt)
            content(now: fixedTime ?? latest)
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
        .navigationTitle("History")
        .toolbar {
            ToolbarItemGroup {
                Button(range.span == .week ? "Previous week" : "Previous month", systemImage: "chevron.left") {
                    range = range.previous(calendar: .current)
                }
                Button(range.span == .week ? "Next week" : "Next month", systemImage: "chevron.right") {
                    if let next = range.next(now: fixedTime ?? .now, calendar: .current) {
                        range = next
                    }
                }
                .disabled(range.next(now: fixedTime ?? .now, calendar: .current) == nil)
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        // A failed read shows a note instead of the chart; the log has the reason.
        if let totals = totals(at: now) {
            Group {
                // A range of time off alone keeps its chart, so it shows as time off, not as forgotten.
                if totals.isEmpty, timeOff.isEmpty {
                    ContentUnavailableView("Nothing tracked", systemImage: "chart.bar")
                } else {
                    // The prototype's main area: 24 pt above, 12 of them under the Week/Month switch so
                    // scrolled rows keep clear of it, 28 pt at the sides, 26 pt between.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            RangeChart(totals: totals, now: now, timeOff: timeOff, open: open)
                            if !timeOff.isEmpty {
                                TimeOffList(days: timeOff)
                            }
                            if let comparison = comparison(of: totals, at: now) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Plan against what happened")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.muted)
                                        .accessibilityAddTraits(.isHeader)
                                    ComparisonRail(comparison: comparison)
                                }
                            }
                            RangeTable(totals: totals.totals, total: totals.total)
                        }
                        .padding(.horizontal, 28)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                    }
                }
            }
            .navigationSubtitle(Text(
                "\(Self.name(of: range)), \(MenuBarLabel.hoursAndMinutes(totals.total.tracked)) tracked",
            ))
        } else {
            ContentUnavailableView("The entries could not be read", systemImage: "exclamationmark.triangle")
        }
    }

    /// The range's totals at `now`, or `nil` once the reason they could not be read is logged.
    private func totals(at now: Date) -> RangeTotals? {
        do {
            return try RangeTotals(range, in: context, now: now, calendar: .current)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read a range's entries: \(error.localizedDescription)")
            return nil
        }
    }

    /// The plans of the range's past days against what happened, or `nil`
    /// when no day compares, or once the reason they could not be read is logged.
    private func comparison(of totals: RangeTotals, at now: Date) -> PlanComparison? {
        do {
            return try PlanComparison(
                days: totals.bars.flatMap(\.days), meetings: meetings,
                workingHours: countdown?.workingHours.hours ?? .standard, in: context, now: now, calendar: .current,
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
                .error("Could not read the range's plans: \(error.localizedDescription)")
            return nil
        }
    }

    /// `12 – 18 Jan 2026` for a week, `January 2026` for a month.
    private static func name(of range: HistoryRange) -> String {
        switch range.span {
        case .week:
            (range.start ..< range.end.addingTimeInterval(-1)).formatted(.interval.day().month().year())
        case .month:
            range.start.formatted(.dateTime.month(.wide).year())
        }
    }
}

/// A timeline that draws at its start, then at each date `next` gives after
/// the one before. Once `next` gives none it waits for good rather than run
/// out: a TimelineView on macOS whose schedule ran out was reported to keep
/// redrawing.
struct SteppedSchedule: TimelineSchedule {
    let next: (Date) -> Date?

    func entries(from start: Date, mode _: TimelineScheduleMode) -> some Sequence<Date> {
        sequence(first: start) { next($0) ?? .distantFuture }
    }
}

/// The totals per workspace and, below each, per project, and per issue
/// under its project, or under the workspace for entries without a project:
/// work, breaks and their sum. Entries without a project count under the
/// workspace alone. In Week and Month it names every number the chart shows
/// in color, and the Day view shows it for one day.
struct RangeTable: View {
    let totals: [RangeTotals.WorkspaceTotal]
    let total: Tally

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TallyRow {
                Text("Workspace")
            } numbers: {
                Text("Work")
                Text("Breaks")
                Text("Total")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.muted)
            .frame(minHeight: 22, alignment: .top)
            // Each row names its columns for VoiceOver.
            .accessibilityHidden(true)
            ForEach(totals) { total in
                Color.line.frame(height: 1)
                TallyLine(time: total.time, name: total.workspace.name.shownName) {
                    WorkspaceName(workspace: total.workspace)
                }
                .fontWeight(.semibold)
                .frame(minHeight: 34)
                // Under the workspace's name, past its dot.
                IssueLines(issues: total.issues, indent: 14)
                ForEach(total.projects) { project in
                    TallyLine(time: project.time, name: project.project.name.shownName) {
                        Text(project.project.name.shownName)
                            .lineLimit(1)
                            .padding(.leading, 14)
                    }
                    .frame(minHeight: 26)
                    IssueLines(issues: project.issues, indent: 28)
                }
                Spacer().frame(height: 4)
            }
            Color.line.frame(height: 1)
            TallyLine(time: total, name: String(localized: "Total")) {
                Text("Total")
            }
            .fontWeight(.semibold)
            .frame(minHeight: 34)
        }
    }
}

/// One row per issue, indented by `indent`: its key and its title, muted,
/// as ``DontBurnCore/Issue/words(in:)`` reads them, and the muted word "own",
/// in a chip, for an own task, which stays in the app.
private struct IssueLines: View {
    let issues: [RangeTotals.IssueTotal]
    let indent: CGFloat

    var body: some View {
        ForEach(issues) { issue in
            TallyLine(time: issue.time, name: name(of: issue)) {
                HStack(spacing: 6) {
                    if let key = issue.words.key {
                        let key = Text(verbatim: key)
                            .monospacedDigit()
                            // A long reference, such as an address, keeps its end, which tells it apart,
                            // as the Tasks list cuts it.
                            .truncationMode(.middle)
                        // The title gives way before the key: it shows only with room for a few letters,
                        // never as a sliver of one, and the key is cut only once the title is gone.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                key
                                    .layoutPriority(1)
                                Text(verbatim: issue.words.title)
                                    .foregroundStyle(Color.muted)
                                    .frame(minWidth: 24, idealWidth: 24, alignment: .leading)
                            }
                            key
                        }
                    } else {
                        // An own task with no reference reads by its title alone, in ink.
                        Text(verbatim: issue.words.title)
                            .foregroundStyle(Color.ink)
                    }
                    if issue.isOwnTask {
                        // A muted chip, as Today's "Logged", so the word never reads as the end of the title.
                        Text("own")
                            .font(.system(size: 11, weight: .medium))
                            .chip(Color.muted, on: Color.sunken, isCompact: true)
                    }
                }
                .lineLimit(1)
                .padding(.leading, indent)
            }
            .frame(minHeight: 26)
        }
    }

    /// `Issue ACM-412, Checkout redirect loops`, `Own task GLX-101, Retry
    /// the nightly import`, or `Own task Fix the footer` for an own task
    /// with no reference, for VoiceOver.
    private func name(of issue: RangeTotals.IssueTotal) -> String {
        let words = issue.words
        guard let key = words.key else { return String(localized: "Own task \(words.title)") }
        if issue.isOwnTask {
            return String(localized: "Own task \(key), \(words.title)")
        }
        return words.title.isEmpty
            ? String(localized: "Issue \(key)")
            : String(localized: "Issue \(key), \(words.title)")
    }
}

/// One row of the table: a name, then work, breaks and total in tabular figures.
private struct TallyLine<Name: View>: View {
    let time: Tally
    /// The name VoiceOver reads first.
    let name: String
    @ViewBuilder let label: Name

    var body: some View {
        TallyRow {
            label
        } numbers: {
            number(time.work)
            number(time.breaks)
            number(time.tracked)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(spokenLabel)
    }

    /// `Acme. Work, 3 hours. Breaks, 15 minutes. Total, 3 hours, 15 minutes.`
    private var spokenLabel: Text {
        let (work, breaks, total) = (spokenTime(time.work), spokenTime(time.breaks), spokenTime(time.tracked))
        return Text("\(name). Work, \(work). Breaks, \(breaks). Total, \(total).")
    }

    /// `1:30`, muted when it is nothing.
    private func number(_ seconds: TimeInterval) -> some View {
        Text(verbatim: MenuBarLabel.hoursAndMinutes(seconds))
            .monospacedDigit()
            .foregroundStyle(seconds > 0 ? Color.ink : Color.muted)
    }
}

/// The table's columns: the name fills the width, and the three numbers stand
/// right-aligned at the end, as the prototype's Time column does.
private struct TallyRow<Name: View, Numbers: View>: View {
    @ViewBuilder let name: Name
    @ViewBuilder let numbers: Numbers

    var body: some View {
        // 48 pt holds a month's `168:00` in semibold. Narrow enough that at the smallest
        // window, 601 pt, with scroll bars shown, an issue line keeps its key whole beside "own".
        HStack(spacing: 10) {
            name
                .frame(maxWidth: .infinity, alignment: .leading)
            Group(subviews: numbers) { columns in
                ForEach(columns) { column in
                    column.frame(width: 48, alignment: .trailing)
                }
            }
        }
    }
}

/// `2 hours, 30 minutes`, for VoiceOver.
func spokenTime(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide))
}
