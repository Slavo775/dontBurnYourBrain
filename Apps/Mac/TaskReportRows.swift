import DontBurnCore
import SwiftData
import SwiftUI

// The parts of Report mode and of a task's detail that show time: the switch, the columns and the lines.

/// Whether the Tasks page shows its list or Report mode.
enum TasksPageMode {
    case list
    case report
}

/// The Tasks page's switch between the list and Report mode.
struct TasksModeSwitch: View {
    @Binding var mode: TasksPageMode

    var body: some View {
        Picker("Show", selection: $mode) {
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

/// The report's and the detail's columns: a name, then Tracked, AI and Total.
enum ReportColumns {
    static let time: CGFloat = 52

    /// The column names, with `name` over the first column.
    static func header(_ name: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: TaskColumns.spacing) {
            Text(verbatim: name).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text("Tracked").frame(width: time, alignment: .trailing)
            Text("AI").frame(width: time, alignment: .trailing)
            Text("Total").frame(width: time, alignment: .trailing)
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

/// One line of time: a name, or a task as it reads, then Tracked, AI and
/// Total, each named for VoiceOver, so AI time never tells itself by colour.
struct ReportLine: View {
    let name: String
    /// The title under a task's reference, or `nil`.
    var subtitle: String?
    let time: TaskTally
    var isBold = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TaskColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .fontWeight(.semibold)
                if let subtitle {
                    Text(verbatim: subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Group {
                number(time.tracked)
                number(time.fromAI)
                number(time.total)
                    .fontWeight(.semibold)
            }
            .monospacedDigit()
        }
        .lineLimit(1)
        .fontWeight(isBold ? .semibold : nil)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(spokenLabel)
    }

    /// A line for `task`, by its reference over its title, or its title alone.
    init(task: OwnTask, time: TaskTally) {
        let words = task.issue.words(in: task.project)
        name = words.name
        subtitle = words.key == nil ? nil : words.title
        self.time = time
    }

    /// A line named `name`.
    init(name: String, time: TaskTally, isBold: Bool = false) {
        self.name = name
        self.time = time
        self.isBold = isBold
    }

    /// `GLX-101, Retry the nightly import, tracked 4 hours, AI 45 minutes, total 4 hours, 45 minutes`.
    private var spokenLabel: Text {
        let named = [name, subtitle].compactMap(\.self).joined(separator: ", ")
        let (tracked, fromAI, total) = (spokenTime(time.tracked), spokenTime(time.fromAI), spokenTime(time.total))
        return Text("\(named), tracked \(tracked), AI \(fromAI), total \(total)")
    }

    /// `1:30`, muted when it is nothing.
    private func number(_ seconds: TimeInterval) -> some View {
        Text(verbatim: MenuBarLabel.hoursAndMinutes(seconds))
            .foregroundStyle(seconds > 0 ? Color.ink : Color.muted)
            .frame(width: ReportColumns.time, alignment: .trailing)
    }
}

/// The top of a task's detail, as rows of its list: its time in all, this
/// week and today, then by day or by week, newest first, each Tracked, AI
/// and Total, see ``DontBurnCore/OwnTaskSummary``.
struct TaskTimeSummary: View {
    let summary: OwnTaskSummary
    @Binding var byWeek: Bool

    var body: some View {
        Group {
            ReportColumns.header("")
            ReportLine(name: String(localized: "Total"), time: summary.total, isBold: true)
            ReportLine(name: String(localized: "This week"), time: summary.thisWeek)
            ReportLine(name: String(localized: "Today"), time: summary.today)
            Picker("Show", selection: $byWeek) {
                Text("By day").tag(false)
                Text("By week").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 12)
            ForEach(byWeek ? summary.weeks : summary.days) { line in
                ReportLine(name: name(of: line), time: line.time)
                    .overlay(alignment: .top) {
                        Color.line.frame(height: 1)
                    }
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

/// AI time accepted onto a task, as a read-only row of its intervals: its
/// day over its start, its length, and the word "AI" where an entry's note
/// stands.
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
            Text("AI")
                .foregroundStyle(Color.muted)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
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
