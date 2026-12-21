import DontBurnCore
import SwiftData
import SwiftUI

/// One row of the day's list other than an entry, in the columns of
/// ``EntryColumns``, with its timeline item's cue in the Workspace column
/// and its timeline words in Kind, so planned and done never look alike:
///
/// - a meeting: a grey dot, its workspace or "no workspace", "meeting",
///   "not tracked", "not counted", "not going", with a faded dot and muted
///   throughout, for one he is not going to, whose time is free, or
///   "counted" once a meeting slot counts it in its workspace's
///   plan, its title as the note, and its button at the end as on
///   the timeline, "Add as meeting", "Count for Acme" or "Remove from
///   tracked time", or "Add", "Count" or "Remove" where those would cut the title;
/// - the running block: its workspace, "running", "paused" or "on a
///   break", and the time left as the note;
/// - a planned block: a dashed dot, "planned" or "missed", its project or
///   issue and note;
/// - a planned break: the cup and its name, "planned" or "taken";
/// - time off for part of the day: the away door and "off";
/// - free time: a muted "Free".
///
/// Only the running block's length is in ink and semibold, as an entry's
/// is. The rest is muted, and free time, time off and a meeting he is not
/// going to are muted throughout.
/// ``DayListView`` hatches the rows of time off and of a meeting that does
/// not count, as the timeline does. In a narrow list the row takes two
/// lines, see ``EntryColumns``.
struct DayListRow: View {
    let row: DayList.Row
    let now: Date
    /// A meeting's button at the row's end, Add, Count or Remove, or `nil`.
    let adding: AddMeeting?
    /// Whether the row takes two lines, see ``EntryColumns/wideFrom``.
    var isNarrow = false

    var body: some View {
        EntryColumns.Row(isNarrow: isNarrow) {
            Text(verbatim: timeRange(row.start, row.end))
                .monospacedDigit()
                .foregroundStyle(isQuiet ? Color.muted : Color.ink)
        } name: {
            HStack(spacing: 6) {
                mark
                    // The cup and the door are wider than a dot, so they overhang it, and the names line up.
                    .frame(width: 8)
                    .accessibilityHidden(true)
                name
            }
            .lineLimit(1)
        } kind: {
            (kind ?? Text(verbatim: ""))
                .lineLimit(1)
                .foregroundStyle(Color.muted)
        } length: {
            Text(MenuBarLabel.hoursAndMinutes(length))
                .fontWeight(isRunning ? .semibold : .regular)
                .monospacedDigit()
                .foregroundStyle(isRunning ? Color.ink : Color.muted)
        } note: {
            (note ?? Text(verbatim: ""))
                .lineLimit(1)
                .foregroundStyle(Color.muted)
                // A meeting's title comes before its button, as on the timeline.
                .layoutPriority(2)
        } end: {
            if let adding {
                // The button says "Add", "Count" or "Remove" where its whole words would cut the title.
                ViewThatFits(in: .horizontal) {
                    adding
                    adding.compact
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .layoutPriority(1)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 30)
    }

    /// Whether it is free time, time off or a meeting he is not going to,
    /// whose time is free, which never read as work.
    private var isQuiet: Bool {
        switch row.kind {
        case .free, .offHours: true
        case let .item(item): item.isSkipped
        case .planned, .pastPlanned: false
        }
    }

    private var isRunning: Bool {
        if case let .item(item) = row.kind, case .runningBlock = item.kind {
            return true
        }
        return false
    }

    /// The timeline's cue before the name.
    @ViewBuilder
    private var mark: some View {
        switch row.kind {
        case let .item(item):
            Circle().fill(item.barColor).frame(width: 8, height: 8)
                // Faded for a meeting he is not going to, as on the timeline.
                .opacity(item.isSkipped ? 0.45 : 1)
        case let .planned(.block(block)):
            PlannedDot(color: plannedColor(block.workspace, isMissed: block.isMissed(at: now)))
        case let .pastPlanned(block):
            PlannedDot(color: plannedColor(block.block.workspace, isMissed: block.isMissed))
        case .planned(.plannedBreak):
            Image(systemName: "cup.and.heat.waves")
                .font(.system(size: 10))
                .foregroundStyle(Color.muted)
                .fixedSize()
        case let .offHours(off):
            Image(systemName: awaySymbol)
                .font(.system(size: 10))
                .foregroundStyle(off.workspace?.color.color ?? Color.muted)
                .fixedSize()
        case .free:
            Color.clear.frame(width: 8, height: 8)
        }
    }

    /// The name in the Workspace column: the workspace's, a break's, or
    /// "Free". A counted meeting names the workspace whose plan counts it.
    @ViewBuilder
    private var name: some View {
        switch row.kind {
        case let .item(item):
            if let workspace = item.offer?.countedFor ?? item.workspace {
                Text(verbatim: workspace.name.shownName)
                    .foregroundStyle(isQuiet ? Color.muted : Color.ink)
            } else {
                Text("no workspace")
                    .foregroundStyle(Color.muted)
            }
        case let .planned(.block(block)):
            Text(verbatim: block.workspace?.name.shownName ?? "")
                .foregroundStyle(block.isMissed(at: now) ? Color.muted : Color.ink)
        case let .pastPlanned(block):
            Text(verbatim: block.block.workspace?.name.shownName ?? "")
                .foregroundStyle(block.isMissed ? Color.muted : Color.ink)
        case let .planned(.plannedBreak(plannedBreak)):
            Text(verbatim: plannedBreak.breakName)
                .foregroundStyle(Color.muted)
        case let .offHours(off):
            Text(verbatim: off.workspace?.name.shownName ?? String(localized: "Every workspace"))
                .foregroundStyle(Color.muted)
        case .free:
            Text("Free")
                .foregroundStyle(Color.muted)
        }
    }

    /// The kind column: what the row is, in its timeline's words.
    private var kind: Text? {
        switch row.kind {
        case let .item(item):
            switch item.kind {
            case .meeting:
                if item.isNotTracked {
                    return Text("not tracked")
                }
                if item.isSkipped {
                    return Text("not going")
                }
                if !item.isCounted {
                    return Text("not counted")
                }
                return item.offer?.countedFor == nil ? Text("meeting") : Text("counted")
            case .entry:
                return nil
            case let .runningBlock(_, status):
                return switch status.state {
                case .paused: Text("paused")
                case .onBreak: Text("on a break")
                default: Text("running")
                }
            }
        case let .planned(item):
            if case let .plannedBreak(plannedBreak) = item {
                return plannedBreak.isStarted ? Text("taken") : Text("planned")
            }
            return item.isMissed(at: now) ? Text("missed") : Text("planned")
        case let .pastPlanned(block):
            return block.isMissed ? Text("missed") : Text("planned")
        case .offHours:
            return Text("off")
        case .free:
            return nil
        }
    }

    /// The length column: the whole length, as the timeline gives it. Free
    /// time's is the length between the times its row shows, as ``freeLength(_:)`` says it.
    private var length: TimeInterval {
        switch row.kind {
        case let .item(item): item.length
        case let .planned(item): TimeInterval(item.plannedMinutes * 60)
        case let .pastPlanned(block): block.interval.duration
        case .offHours: row.end.timeIntervalSince(row.start)
        case .free: DateInterval(start: row.start, end: row.end).inWholeMinutes.duration
        }
    }

    /// The note column: a meeting's title, the running block's time left,
    /// or a planned block's project or issue and its note. Kind already
    /// says that the block runs, so the note says only what is left.
    private var note: Text? {
        switch row.kind {
        case let .item(item):
            switch item.kind {
            case .meeting:
                Text(verbatim: item.title)
            case let .runningBlock(_, status):
                Text("\(MenuBarLabel.hoursAndMinutes(status.countdownLeft ?? 0)) left")
            case .entry:
                nil
            }
        case let .planned(.block(block)): plannedNote(of: block)
        case let .pastPlanned(block): plannedNote(of: block.block)
        case .planned(.plannedBreak), .offHours, .free: nil
        }
    }

    /// A planned block's project or issue, as the timeline shows it beside
    /// the name, then its note as one line, as the timeline shows it below,
    /// or `nil` for neither.
    private func plannedNote(of block: TimeBlock) -> Text? {
        let parts = [plannedDetail(of: block), block.note.shownNote].compactMap(\.self).filter { !$0.isEmpty }
        return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: ", "))
    }

    /// A planned block's color: its workspace's, grey once missed, as the timeline outlines a plan.
    private func plannedColor(_ workspace: Workspace?, isMissed: Bool) -> Color {
        isMissed ? Color.muted : workspace?.color.color ?? Color.muted
    }
}

/// The dot of a planned block: a dashed ring, as the timeline outlines a plan.
private struct PlannedDot: View {
    let color: Color

    var body: some View {
        Circle()
            .strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [2, 1.5]))
            .frame(width: 8, height: 8)
    }
}

/// The sample day's rows other than entries, with every sample calendar counted.
@MainActor
private func dayListRowPreview() -> some View {
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(now, in: .current, events: SampleData.meetings(on: now, in: .current), choices: counted)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    let rows = ModelContainer.sample.flatMap { container -> [DayList.Row]? in
        let context = container.mainContext
        guard let log = try? DayLog(day: now, in: context, now: now, calendar: .current),
              let planning = try? PlanningDay(meetings, workingHours: .standard, in: context, now: now),
              let timeline = try? DayTimeline(
                  day: now, entries: log.items, meetings: meetings, choices: counted, in: context, now: now,
                  calendar: .current, workingHours: .standard,
              )
        else { return nil }
        return DayList(timeline, planning: planning).rows.filter {
            if case let .item(item) = $0.kind, case .entry = item.kind {
                return false
            }
            return true
        }
    }
    // Wide, then as narrow as the smallest window draws it.
    return HStack(alignment: .top, spacing: 40) {
        ForEach([false, true], id: \.self) { isNarrow in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows ?? []) { DayListRow(row: $0, now: now, adding: nil, isNarrow: isNarrow) }
            }
            .frame(width: isNarrow ? 330 : 720)
        }
    }
    .padding(20)
}

#Preview {
    dayListRowPreview()
}
