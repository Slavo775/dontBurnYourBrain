import DontBurnCore
import SwiftData
import SwiftUI

// The parts of Report mode and of a task's detail that show time: the switch, the columns and the lines.

/// Whether the Tasks page shows its list or Report mode.
enum TasksPageMode {
    case list
    case report
}

/// The Tasks page's switch between the list and Report mode, at the top
/// left of the page in both, so it never moves.
struct TasksModeSwitch: View {
    @Binding var mode: TasksPageMode

    var body: some View {
        Picker("View", selection: $mode) {
            Text("List").tag(TasksPageMode.list)
            Text("Report").tag(TasksPageMode.report)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.top, 16)
    }
}

/// The report's and the detail's columns, drawn as History's table: a
/// name, then Tracked, AI and Total, so measured and AI time are told apart
/// in words. The Tasks list's 44 pt columns rather than History's 64 pt, so
/// the name keeps about 165 pt at the window's narrowest.
enum ReportColumns {
    static let time = TaskColumns.time
    static let spacing = TaskColumns.spacing
    /// A task's line starts past its project's dot, as History's lines under a workspace.
    static let indent: CGFloat = 14

    /// The column names, with `name` over the first column, in History's caption.
    static func header(_ name: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: spacing) {
            Text(verbatim: name).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text("Tracked").frame(width: time, alignment: .trailing)
            Text("AI").frame(width: time, alignment: .trailing)
            Text("Total").frame(width: time, alignment: .trailing)
        }
        .lineLimit(1)
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.muted)
        .frame(minHeight: 22, alignment: .top)
        // Each row names its columns for VoiceOver.
        .accessibilityHidden(true)
    }
}

/// One line of time, as History's table draws one: a name, then Tracked,
/// AI and Total in tabular figures, a number that is nothing muted. VoiceOver
/// reads the name with each number, so AI time never tells itself by colour.
struct ReportLine<Name: View>: View {
    let time: TaskTally
    /// What VoiceOver reads: the name, then each number with its column's.
    let spoken: Text
    @ViewBuilder let name: Name

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ReportColumns.spacing) {
            name
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            number(time.tracked)
            number(time.fromAI)
            number(time.total)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(spoken)
    }

    /// `GLX-101, Retry the nightly import, tracked 4 hours, AI 45 minutes, total 4 hours, 45 minutes`.
    static func spokenLabel(_ name: String, _ time: TaskTally) -> Text {
        let (tracked, fromAI, total) = (spokenTime(time.tracked), spokenTime(time.fromAI), spokenTime(time.total))
        return Text("\(name), tracked \(tracked), AI \(fromAI), total \(total)")
    }

    /// `1:30`, muted when it is nothing.
    private func number(_ seconds: TimeInterval) -> some View {
        Text(verbatim: MenuBarLabel.hoursAndMinutes(seconds))
            .monospacedDigit()
            .foregroundStyle(seconds > 0 ? Color.ink : Color.muted)
            .frame(width: ReportColumns.time, alignment: .trailing)
    }
}

extension ReportLine where Name == Text {
    /// A line named `name`, in the row's own weight.
    init(_ name: String, time: TaskTally) {
        self.init(time: time, spoken: Self.spokenLabel(name, time)) { Text(verbatim: name) }
    }
}

/// A project's line in the report, as History's workspace line: its
/// workspace's dot and `Globex · Data platform`, in semibold.
struct ReportProjectLine: View {
    let project: Project
    let time: TaskTally

    var body: some View {
        let name = "\(project.workspace?.name.shownName ?? "") · \(project.name.shownName)"
        ReportLine(time: time, spoken: ReportLine<Text>.spokenLabel(name, time)) {
            HStack(spacing: 6) {
                Circle()
                    .fill(project.workspace?.color.color ?? .clear)
                    .frame(width: 8, height: 8)
                Text(verbatim: name)
            }
        }
        .fontWeight(.semibold)
        .frame(minHeight: 34)
    }
}

/// A task's line in the report, under its project and past its dot: the
/// task as the Tasks list reads it, its reference in semibold, cut in the
/// middle when long, over its muted title, or its title alone. A done task
/// is muted, with a check where the dot stands above.
struct ReportTaskLine: View {
    let task: OwnTask
    let time: TaskTally

    var body: some View {
        let words = task.issue.words(in: task.project)
        let isDone = task.state == .done
        ReportLine(time: time, spoken: Self.spokenLabel(task, time)) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                // Always there, so every task starts past the dot.
                Text(Image(systemName: "checkmark"))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.muted)
                    .opacity(isDone ? 1 : 0)
                    .frame(width: ReportColumns.indent, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: words.name)
                        .fontWeight(.semibold)
                        .foregroundStyle(isDone ? Color.muted : Color.ink)
                        // A long reference, such as an address, keeps its end, which tells it apart.
                        .truncationMode(words.key == nil ? .tail : .middle)
                    if words.key != nil {
                        Text(verbatim: words.title)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                    }
                }
            }
        }
        .padding(.vertical, 5)
        .frame(minHeight: 26)
    }

    /// `GLX-101, Retry the nightly import, tracked …`, with "done" after the title for a done task.
    static func spokenLabel(_ task: OwnTask, _ time: TaskTally) -> Text {
        let name = [task.reference, task.title].compactMap(\.self).joined(separator: ", ")
        guard task.state == .done else { return ReportLine<Text>.spokenLabel(name, time) }
        let (tracked, fromAI, total) = (spokenTime(time.tracked), spokenTime(time.fromAI), spokenTime(time.total))
        return Text("\(name), done, tracked \(tracked), AI \(fromAI), total \(total)")
    }
}

/// The top of a task's detail, as rows of its list, drawn as History's
/// table: its time in all, this week and today, then by day or by week,
/// newest first, each Tracked, AI and Total, see ``DontBurnCore/OwnTaskSummary``.
struct TaskTimeSummary: View {
    let summary: OwnTaskSummary
    @Binding var byWeek: Bool

    var body: some View {
        Group {
            ReportColumns.header("")
            ReportLine(String(localized: "Total"), time: summary.total)
                .fontWeight(.semibold)
                .frame(minHeight: 26)
                .overlay(alignment: .top) {
                    Color.line.frame(height: 1)
                }
            ReportLine(String(localized: "This week"), time: summary.thisWeek)
                .frame(minHeight: 26)
            ReportLine(String(localized: "Today"), time: summary.today)
                .frame(minHeight: 26)
            Picker("Time by", selection: $byWeek) {
                Text("By day").tag(false)
                Text("By week").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 14)
            .padding(.bottom, 6)
            ForEach(byWeek ? summary.weeks : summary.days) { line in
                ReportLine(name(of: line), time: line.time)
                    .frame(minHeight: 26)
            }
        }
        .taskListRow()
        .selectionDisabled()
    }

    /// `Wed, 16 Dec`, or `Week of 14 Dec`.
    private func name(of line: OwnTaskSummary.Line) -> String {
        byWeek
            ? String(localized: "Week of \(line.start.formatted(.dateTime.day().month(.abbreviated)))")
            : line.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// AI time accepted onto a task, as a read-only row of its intervals, drawn
/// as an entry's: its day over its start, its length, and the word "AI"
/// where an entry names its source, under the note.
struct AcceptedRow: View {
    let accepted: AcceptedProposal

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TaskColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: accepted.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .fontWeight(.semibold)
                Text("from \(timeOfDay(accepted.start))")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
            .frame(width: IntervalColumns.day, alignment: .leading)
            Text(verbatim: MenuBarLabel.hoursAndMinutes(TimeInterval(accepted.minutes * 60)))
                .fontWeight(.semibold)
                .frame(width: TaskColumns.time, alignment: .trailing)
            // AI time has no note, so its line stays empty over the source.
            IntervalNote(note: "", source: Text("AI"))
        }
        .lineLimit(1)
        .monospacedDigit()
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(spokenLabel)
    }

    /// "Tuesday 15 December, AI, from 13:00, 45 minutes".
    private var spokenLabel: Text {
        let day = accepted.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let length = spokenTime(TimeInterval(accepted.minutes * 60))
        return Text("\(day), AI, from \(timeOfDay(accepted.start)), \(length)")
    }
}

/// An interval's last column: its note, muted, over the muted word for
/// where its time came from, on the line of its times.
struct IntervalNote: View {
    let note: String
    let source: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // A space keeps an empty note's line, so the source stays on the second line.
            Text(verbatim: note.isEmpty ? " " : note)
                .foregroundStyle(Color.muted)
            source
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
#Preview {
    @Previewable @State var byWeek = false
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    let context = ModelContainer.sample?.mainContext
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    let task = context.flatMap { try? $0.fetch(FetchDescriptor<OwnTask>()) }?.first { $0.reference == "GLX-101" }
    if let context, let task, let intervals = try? OwnTaskIntervals(task, in: context, now: now, calendar: .current) {
        List {
            TasksModeSwitch(mode: .constant(.report))
            TaskTimeSummary(summary: intervals.summary, byWeek: $byWeek)
        }
        .listStyle(.plain)
        .frame(width: 391, height: 500)
    }
}
#endif
