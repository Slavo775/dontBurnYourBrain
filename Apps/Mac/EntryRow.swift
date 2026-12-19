import DontBurnCore
import SwiftUI

/// One entry's part of the day: time range, workspace, kind, length and
/// note, and "logged" at its end when its row of the day's review is in the
/// tracker as it is here.
struct EntryRow: View {
    let item: DayLog.Item
    var isLogged = false
    /// Whether the row takes two lines, see ``EntryColumns/wideFrom``.
    var isNarrow = false

    var body: some View {
        let note = item.shownNote
        EntryColumns.Row(isNarrow: isNarrow) {
            (item.isRunning ? Text("\(timeOfDay(item.start))–now") : Text(verbatim: timeRange(item.start, item.end)))
                .monospacedDigit()
        } name: {
            if let workspace = item.entry.workspace {
                WorkspaceName(workspace: workspace)
            }
        } kind: {
            Text(item.entry.kind.name)
                .foregroundStyle(Color.muted)
        } length: {
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(item.counts ? Color.ink : Color.muted)
        } note: {
            Text(verbatim: note ?? "")
                .lineLimit(1)
                .foregroundStyle(Color.muted)
        } end: {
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
///
/// Narrower than ``wideFrom``, as in the smallest window with the sidebar
/// open, a row takes two lines, as Proposed's do: the time, the name and the
/// length at the row's end, then the kind under the time and the note under
/// the name, with a meeting's button or "logged" at the end of that line.
enum EntryColumns {
    static let spacing: CGFloat = 16
    static let time: CGFloat = 130
    static let workspace: CGFloat = 130
    /// Wide enough for the plan's and the meetings' words, "not counted" the widest.
    static let kind: CGFloat = 80
    static let length: CGFloat = 50
    /// What the note keeps beside all the other columns on one line.
    static let note: CGFloat = 120
    /// The rows' width from which every column fits on one line: 574 pt, a
    /// window of about 801 pt with the sidebar, or 818 pt with scroll bars always shown.
    static let wideFrom: CGFloat = time + workspace + kind + length + note + 4 * spacing

    /// The header, which sets `isNarrow` for every row by its own width, a row's.
    @MainActor static func header(isNarrow: Binding<Bool>) -> some View {
        Row(isNarrow: isNarrow.wrappedValue) {
            Text("Time")
        } name: {
            Text("Workspace")
        } kind: {
            Text("Kind")
        } length: {
            Text("Length")
        } note: {
            Text("Note")
        } end: {
            Spacer(minLength: 0)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.muted)
        .onGeometryChange(for: Bool.self) { $0.size.width < wideFrom } action: { isNarrow.wrappedValue = $0 }
    }

    /// One row in the columns: on one line, or on two when `isNarrow`.
    /// `end` follows the note on its line, so a meeting's button stays beside its title.
    struct Row<Time: View, Name: View, Kind: View, Length: View, Note: View, End: View>: View {
        let isNarrow: Bool
        @ViewBuilder let time: Time
        @ViewBuilder let name: Name
        @ViewBuilder let kind: Kind
        @ViewBuilder let length: Length
        @ViewBuilder let note: Note
        @ViewBuilder let end: End

        var body: some View {
            if isNarrow {
                // VoiceOver follows the lines, as the screen shows them.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: EntryColumns.spacing) {
                        time.frame(width: EntryColumns.time, alignment: .leading)
                        name.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        length.frame(width: EntryColumns.length, alignment: .trailing)
                    }
                    HStack(spacing: EntryColumns.spacing) {
                        kind.frame(width: EntryColumns.time, alignment: .leading)
                        note
                        end
                    }
                }
                .padding(.vertical, 4)
            } else {
                HStack(spacing: EntryColumns.spacing) {
                    time.frame(width: EntryColumns.time, alignment: .leading)
                    name.frame(width: EntryColumns.workspace, alignment: .leading)
                    kind.frame(width: EntryColumns.kind, alignment: .leading)
                    length.frame(width: EntryColumns.length, alignment: .trailing)
                    note
                    end
                }
            }
        }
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
