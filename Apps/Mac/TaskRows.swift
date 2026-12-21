import DontBurnCore
import SwiftData
import SwiftUI

// The rows of the Tasks page's two lists, its tasks and a task's intervals, and their columns.

/// One task's row, as Proposed draws an issue's: the workspace's dot and
/// the task as it reads, its reference or else its title, with the title
/// under a reference, then its time this week and in total, and when it was
/// last worked on. A done task has a check in place of the dot and is muted.
struct TaskRow: View {
    let row: OwnTaskList.Row

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TaskColumns.spacing) {
            task
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Group {
                Text(verbatim: row.time.thisWeek > 0 ? MenuBarLabel.hoursAndMinutes(row.time.thisWeek) : "–")
                    .foregroundStyle(row.time.thisWeek > 0 ? Color.ink : Color.muted)
                    .frame(width: TaskColumns.time, alignment: .trailing)
                Text(verbatim: MenuBarLabel.hoursAndMinutes(row.time.total))
                    .fontWeight(.semibold)
                    .frame(width: TaskColumns.time, alignment: .trailing)
                Text(verbatim: row.time.lastWorked?.formatted(.dateTime.day().month(.abbreviated)) ?? "–")
                    .foregroundStyle(Color.muted)
                    .frame(width: TaskColumns.lastWorked, alignment: .trailing)
            }
            .monospacedDigit()
        }
        .lineLimit(1)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    private var task: some View {
        let words = row.task.issue.words(in: row.task.project)
        let isDone = row.task.state == .done
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.muted)
                        .frame(width: 8)
                } else {
                    Circle()
                        .fill(row.task.project?.workspace?.color.color ?? .clear)
                        .frame(width: 8, height: 8)
                }
                Text(verbatim: words.name)
                    .fontWeight(.semibold)
                    .foregroundStyle(isDone ? Color.muted : Color.ink)
                    // A long reference, such as an address, keeps its end, which tells it apart.
                    .truncationMode(words.key == nil ? .tail : .middle)
            }
            if words.key != nil {
                Text(verbatim: words.title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    /// "GLX-101, Retry the nightly import, this week 1 hour, total 3 hours,
    /// last worked 12 January", with "done" after the title for a done task.
    static func spokenLabel(_ row: OwnTaskList.Row) -> Text {
        let name = [row.task.reference, row.task.title].compactMap(\.self).joined(separator: ", ")
        let week = spokenTime(row.time.thisWeek), total = spokenTime(row.time.total)
        let last = row.time.lastWorked?.formatted(.dateTime.day().month(.wide)) ?? String(localized: "never")
        return row.task.state == .done
            ? Text("\(name), done, this week \(week), total \(total), last worked \(last)")
            : Text("\(name), this week \(week), total \(total), last worked \(last)")
    }
}

/// The list's columns and their header, drawn as Proposed's. The reference
/// and the title share the Task column, as an issue's key and title do
/// there, so the title keeps its room at the window's narrowest.
enum TaskColumns {
    /// Narrower than Proposed's 16 pt, so the Task column keeps about 155 pt at 601 pt.
    static let spacing: CGFloat = 12
    static let time: CGFloat = 44
    static let lastWorked: CGFloat = 56

    static var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: spacing) {
            Text("Task").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text("This week").frame(width: time, alignment: .trailing)
            Text("Total").frame(width: time, alignment: .trailing)
            Text("Last worked").frame(width: lastWorked, alignment: .trailing)
        }
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.muted)
        .padding(.bottom, 6)
        .frame(minHeight: 30, alignment: .bottom)
        // Each row names its columns for VoiceOver.
        .accessibilityHidden(true)
    }
}

extension View {
    /// A row of the Tasks page's lists: 28 pt in from each side, as Time
    /// review's and Proposed's rows, with no separator of the list's own.
    func taskListRow() -> some View {
        // The list's own 8 pt make the 28.
        listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowSeparator(.hidden)
    }
}

/// One entry of a task, as Proposed draws a meeting: its day over its
/// times, then its length, muted when it does not count as tracked, as on
/// Today's list, and its note over the word for its source, "timer", "by
/// hand" or "calendar", so its source never tells itself by colour.
struct IntervalRow: View {
    let item: DayLog.Item

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TaskColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .fontWeight(.semibold)
                (item.isRunning
                    ? Text("\(timeOfDay(item.start))–now") : Text(verbatim: timeRange(item.start, item.end)))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
            .frame(width: IntervalColumns.day, alignment: .leading)
            Text(verbatim: MenuBarLabel.hoursAndMinutes(item.length))
                .fontWeight(.semibold)
                .foregroundStyle(item.counts ? Color.ink : Color.muted)
                .frame(width: TaskColumns.time, alignment: .trailing)
            IntervalNote(note: item.shownNote ?? "", source: Text(Self.source(of: item.entry)))
        }
        .lineLimit(1)
        .monospacedDigit()
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    /// "Monday 12 January, from 13:30 to 15:30, 2 hours, by hand, the note".
    static func spokenLabel(_ item: DayLog.Item) -> Text {
        let day = item.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let until = item.isRunning ? String(localized: "now") : timeOfDay(item.end)
        let length = spokenTime(item.length)
        let source = String(localized: source(of: item.entry))
        guard let note = item.shownNote else {
            return Text("\(day), from \(timeOfDay(item.start)) to \(until), \(length), \(source)")
        }
        return Text("\(day), from \(timeOfDay(item.start)) to \(until), \(length), \(source), \(note)")
    }

    /// The word for where `entry`'s time came from, as the CSV file writes it.
    private static func source(of entry: TimeEntry) -> LocalizedStringResource {
        switch entry.source {
        case .timer: "timer"
        case .manual: "by hand"
        case .calendar: "calendar"
        }
    }
}

/// The intervals' columns and their header, drawn as the Tasks list's.
enum IntervalColumns {
    /// Wide enough for "Wed, 30 Sept" in semibold.
    static let day: CGFloat = 96

    static var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: TaskColumns.spacing) {
            Text("Day").frame(width: day, alignment: .leading)
            Text("Length").frame(width: TaskColumns.time, alignment: .trailing)
            Text("Note").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .lineLimit(1)
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.muted)
        .padding(.bottom, 6)
        .frame(minHeight: 30, alignment: .bottom)
        // Each row names its columns for VoiceOver.
        .accessibilityHidden(true)
    }
}

#Preview {
    let context = ModelContainer.sample?.mainContext
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    let list = context.flatMap { try? OwnTaskList(in: $0, filter: .all, search: "", now: now, calendar: .current) }
    VStack(alignment: .leading, spacing: 0) {
        TaskColumns.header
        ForEach(list?.rows ?? []) { row in
            TaskRow(row: row)
        }
    }
    .padding(.horizontal, 28)
    .frame(width: 391)
}
