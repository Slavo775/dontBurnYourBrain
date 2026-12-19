import DontBurnCore
import SwiftUI

/// One entry's part of the day: time range, workspace, kind, length and
/// note, and "logged" at its end when its row of the day's review is in the
/// tracker as it is here.
struct EntryRow: View {
    let item: DayLog.Item
    var isLogged = false

    var body: some View {
        let note = item.shownNote
        HStack(spacing: EntryColumns.spacing) {
            (item.isRunning ? Text("\(timeOfDay(item.start))–now") : Text(verbatim: timeRange(item.start, item.end)))
                .monospacedDigit()
                .frame(width: EntryColumns.time, alignment: .leading)
            Group {
                if let workspace = item.entry.workspace {
                    WorkspaceName(workspace: workspace)
                }
            }
            .frame(width: EntryColumns.workspace, alignment: .leading)
            Text(item.entry.kind.name)
                .foregroundStyle(Color.muted)
                .frame(width: EntryColumns.kind, alignment: .leading)
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(item.counts ? Color.ink : Color.muted)
                .frame(width: EntryColumns.length, alignment: .trailing)
            Text(verbatim: note ?? "")
                .lineLimit(1)
                .foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            if isLogged {
                LoggedMark()
            }
        }
        .frame(minHeight: 30)
        // The whole note, which the Note column may cut.
        .help(Text(verbatim: note ?? ""))
    }
}

/// What the list does with an entry, through the sheets ``DayView`` holds.
struct EntryActions {
    let edit: (TimeEntry) -> Void
    let split: (TimeEntry) -> Void
    let delete: (TimeEntry) -> Void
}

/// The list's column widths and its header, after the prototype's History table.
enum EntryColumns {
    static let spacing: CGFloat = 16
    static let time: CGFloat = 130
    static let workspace: CGFloat = 130
    /// Wide enough for the plan's and the meetings' words, "not counted" the widest.
    static let kind: CGFloat = 80
    static let length: CGFloat = 50

    static var header: some View {
        HStack(spacing: spacing) {
            Text("Time").frame(width: time, alignment: .leading)
            Text("Workspace").frame(width: workspace, alignment: .leading)
            Text("Kind").frame(width: kind, alignment: .leading)
            Text("Length").frame(width: length, alignment: .trailing)
            Text("Note")
            Spacer(minLength: 0)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.muted)
    }
}

/// A workspace's dot and name.
struct WorkspaceName: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(workspace.color.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(workspace.name.shownName)
                .lineLimit(1)
        }
    }
}
