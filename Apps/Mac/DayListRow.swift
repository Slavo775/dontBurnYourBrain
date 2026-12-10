import DontBurnCore
import SwiftUI

/// One row of the day's list other than an entry, in the columns of
/// ``EntryColumns``, with its timeline item's cue: a dashed dot and
/// "planned" or "missed" for a planned block, a grey dot and "meeting",
/// "not tracked" or "not counted" for a meeting, the cup for a break, a
/// muted "Free" for free time, and time off hatched behind its row. A first
/// cut, before the Designer's look.
struct DayListRow: View {
    let row: DayList.Row
    let now: Date
    /// "Add as meeting" at the row's end, or `nil`.
    let adding: AddMeeting?

    var body: some View {
        HStack(spacing: EntryColumns.spacing) {
            Text(verbatim: timeRange(row.start, row.end))
                .monospacedDigit()
                .foregroundStyle(isQuiet ? Color.muted : Color.ink)
                .frame(width: EntryColumns.time, alignment: .leading)
            name
                .lineLimit(1)
                .frame(width: EntryColumns.workspace, alignment: .leading)
            (kind ?? Text(verbatim: ""))
                .foregroundStyle(Color.muted)
                .frame(width: EntryColumns.kind, alignment: .leading)
            Text(MenuBarLabel.hoursAndMinutes(length))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(Color.muted)
                .frame(width: EntryColumns.length, alignment: .trailing)
            (note ?? Text(verbatim: ""))
                .lineLimit(1)
                .foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            adding
        }
        .frame(minHeight: 30)
    }

    /// Whether it is free time or time off, which never reads as work.
    private var isQuiet: Bool {
        switch row.kind {
        case .free, .offHours: true
        case .item, .planned, .pastPlanned: false
        }
    }

    /// The workspace column: its cue and name.
    @ViewBuilder
    private var name: some View {
        switch row.kind {
        case let .item(item):
            switch item.kind {
            case .meeting:
                HStack(spacing: 6) {
                    Circle().fill(Color.muted).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(verbatim: item.workspace?.name.shownName ?? "")
                }
            case .entry, .runningBlock:
                if let workspace = item.workspace {
                    WorkspaceName(workspace: workspace)
                }
            }
        case let .planned(.block(block)):
            PlannedName(workspace: block.workspace, isMissed: block.isMissed(at: now))
        case let .pastPlanned(block):
            PlannedName(workspace: block.block.workspace, isMissed: block.isMissed)
        case let .planned(.plannedBreak(plannedBreak)):
            HStack(spacing: 6) {
                Image(systemName: "cup.and.heat.waves").accessibilityHidden(true)
                Text(verbatim: plannedBreak.breakName)
            }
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
                return item.isCounted ? Text("meeting") : Text("not counted")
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
            return Text("Off")
        case .free:
            return nil
        }
    }

    /// The length column: the whole length, as the timeline gives it.
    private var length: TimeInterval {
        switch row.kind {
        case let .item(item): item.length
        case let .planned(item): TimeInterval(item.plannedMinutes * 60)
        case let .pastPlanned(block): block.interval.duration
        case .offHours, .free: row.end.timeIntervalSince(row.start)
        }
    }

    /// The note column: a meeting's title, the running block's time left,
    /// or a planned block's note. A break's note is its name.
    private var note: Text? {
        switch row.kind {
        case let .item(item):
            switch item.kind {
            case .meeting: Text(verbatim: item.title)
            case .runningBlock: item.blockStatus
            case .entry: nil
            }
        case let .planned(.block(block)): Text(verbatim: block.note)
        case let .pastPlanned(block): Text(verbatim: block.block.note)
        case .planned(.plannedBreak), .offHours, .free: nil
        }
    }
}

/// A planned block's workspace with a dashed dot in its color, grey and
/// muted once missed, as the timeline outlines a plan.
private struct PlannedName: View {
    let workspace: Workspace?
    let isMissed: Bool

    var body: some View {
        let color = isMissed ? Color.muted : workspace?.color.color ?? Color.muted
        HStack(spacing: 6) {
            Circle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [2, 1.5]))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(verbatim: workspace?.name.shownName ?? "")
                .foregroundStyle(isMissed ? Color.muted : Color.ink)
        }
    }
}
