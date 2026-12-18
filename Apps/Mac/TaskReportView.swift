import DontBurnCore
import os
import SwiftData
import SwiftUI

/// Report mode on the Tasks page: the time on each own task in a week, a
/// month or days he chose, Tracked, AI and in total, grouped by project with
/// a total per project, see ``DontBurnCore/OwnTaskReport``. Filters by
/// workspace, project and state stand above the rows, and Export… saves the
/// shown intervals as a CSV file.
///
/// ↑ and ↓ choose a row, and Return, Space or a click opens its task's
/// detail. The report is read at `now`, the moment the page was drawn: the
/// page draws again after each save, not every second.
struct TaskReportView: View {
    let context: ModelContext
    let now: Date
    /// The days shown, or `nil` for this week until he picks others.
    @Binding var shownPeriod: ReportPeriod?
    @Binding var filter: OwnTaskList.Filter
    @Binding var workspaceID: UUID?
    @Binding var projectID: UUID?
    @Binding var chosen: UUID?
    /// Opens a task's detail.
    let open: (OwnTask) -> Void

    @State private var exportFailed = false
    @FocusState private var isFocused: Bool

    /// The days shown.
    private var period: ReportPeriod {
        get { shownPeriod ?? .thisWeek(now: now, calendar: .current) }
        nonmutating set { shownPeriod = newValue }
    }

    init(
        context: ModelContext, now: Date, period: Binding<ReportPeriod?>, filter: Binding<OwnTaskList.Filter>,
        workspaceID: Binding<UUID?>, projectID: Binding<UUID?>, chosen: Binding<UUID?>,
        open: @escaping (OwnTask) -> Void,
    ) {
        self.context = context
        self.now = now
        _shownPeriod = period
        _filter = filter
        _workspaceID = workspaceID
        _projectID = projectID
        _chosen = chosen
        self.open = open
    }

    var body: some View {
        let report = report()
        VStack(alignment: .leading, spacing: 8) {
            periodBar
            if let report {
                filterBar(report)
            }
            Group {
                if let report {
                    if report.rows.isEmpty {
                        ContentUnavailableView("No time on tasks", systemImage: "chart.bar")
                    } else {
                        rows(report)
                    }
                } else {
                    ContentUnavailableView("The report could not be read", systemImage: "exclamationmark.triangle")
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.top, 8)
        .alert("The file could not be saved", isPresented: $exportFailed) {
            Button("OK") {}
        }
    }

    /// Week, Month or Custom with previous and next, over the period's
    /// name, or the first and the last day.
    private var periodBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Period", selection: Binding(get: { period.kind }, set: {
                    period = period.switched(to: $0, now: now, calendar: .current)
                })) {
                    Text("Week").tag(ReportPeriod.Kind.week)
                    Text("Month").tag(ReportPeriod.Kind.month)
                    Text("Custom").tag(ReportPeriod.Kind.custom)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                if period.range != nil {
                    Spacer(minLength: 0)
                    Button("Previous", systemImage: "chevron.left") {
                        if let previous = period.previous(calendar: .current) {
                            period = previous
                        }
                    }
                    Button("Next", systemImage: "chevron.right") {
                        if let next = period.next(now: now, calendar: .current) {
                            period = next
                        }
                    }
                    .disabled(period.next(now: now, calendar: .current) == nil)
                }
            }
            .labelStyle(.iconOnly)
            if period.range != nil {
                Text(verbatim: name(of: period))
                    .font(.headline)
            } else {
                HStack(spacing: 8) {
                    DatePicker("From", selection: Binding(get: { period.start }, set: {
                        period = ReportPeriod(from: $0, through: period.lastDay(calendar: .current), calendar: .current)
                    }), displayedComponents: .date)
                    DatePicker("To", selection: Binding(get: { period.lastDay(calendar: .current) }, set: {
                        period = ReportPeriod(from: period.start, through: $0, calendar: .current)
                    }), in: period.start..., displayedComponents: .date)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 28)
    }

    /// Open, Done or All and Export…, over the workspace and the project.
    private func filterBar(_ report: OwnTaskReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Show", selection: $filter) {
                    Text("Open").tag(OwnTaskList.Filter.open)
                    Text("Done").tag(OwnTaskList.Filter.done)
                    Text("All").tag(OwnTaskList.Filter.all)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
                Button("Export…") {
                    export(report)
                }
                .help(Text("Save the shown intervals as a CSV file"))
                .disabled(report.rows.isEmpty)
            }
            HStack(spacing: 8) {
                filters(report)
            }
        }
        .padding(.horizontal, 28)
    }

    /// The workspace and the project.
    @ViewBuilder
    private func filters(_ report: OwnTaskReport) -> some View {
        Picker("Workspace", selection: Binding(get: { report.workspace?.id }, set: { workspaceID = $0 })) {
            Text("All workspaces").tag(UUID?.none)
            ForEach(report.workspaces) { workspace in
                Text(verbatim: workspace.name.shownName).tag(UUID?.some(workspace.id))
            }
        }
        .labelsHidden()
        Picker("Project", selection: Binding(get: { report.project?.id }, set: { projectID = $0 })) {
            Text("All projects").tag(UUID?.none)
            ForEach(report.projects) { project in
                Text(verbatim: project.name.shownName).tag(UUID?.some(project.id))
            }
        }
        .labelsHidden()
    }

    /// The rows under their project's name and totals, then the total.
    private func rows(_ report: OwnTaskReport) -> some View {
        List(selection: $chosen) {
            ReportColumns.header(String(localized: "Task"))
                .taskListRow()
                .selectionDisabled()
            ForEach(report.groups) { group in
                ReportLine(name: projectName(group.project), time: group.time, isBold: true)
                    .taskListRow()
                    .selectionDisabled()
                ForEach(group.rows) { row in
                    Button {
                        open(row.task)
                    } label: {
                        ReportLine(task: row.task, time: row.time)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) {
                        Color.line.frame(height: 1)
                    }
                    .taskListRow()
                    .tag(row.id)
                }
            }
            ReportLine(name: String(localized: "Total"), time: report.total, isBold: true)
                .overlay(alignment: .top) {
                    Color.line.frame(height: 1)
                }
                .taskListRow()
                .selectionDisabled()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(keys: [.return, .space], phases: .down) { _ in
            guard case let .open(task) = report.action(.open, on: chosen) else { return .ignored }
            open(task)
            return .handled
        }
    }

    /// `Globex · Data platform`.
    private func projectName(_ project: Project) -> String {
        "\(project.workspace?.name.shownName ?? "") · \(project.name.shownName)"
    }

    /// `14 – 20 Dec 2026` for a week and days he chose, `December 2026` for a month.
    private func name(of period: ReportPeriod) -> String {
        guard period.kind != .month else { return period.start.formatted(.dateTime.month(.wide).year()) }
        return (period.start ..< period.end.addingTimeInterval(-1)).formatted(.interval.day().month().year())
    }

    /// The report at `now`, or `nil` once the reason it could not be read is logged.
    private func report() -> OwnTaskReport? {
        do {
            return try OwnTaskReport(
                in: context, period: period, filter: filter, workspace: workspaceID, project: projectID, now: now,
                calendar: .current,
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not read the report: \(error.localizedDescription)")
            return nil
        }
    }

    /// Asks where to save the shown intervals as CSV, then writes them there once.
    private func export(_ report: OwnTaskReport) {
        let calendar = Calendar.current
        let dates = HistoryView.fileName(for: report.period.interval, calendar: calendar)
        saveCSV(report.csv(timeZone: calendar.timeZone), named: String(localized: "Tasks \(dates)")) {
            exportFailed = true
        }
    }
}

#Preview {
    @Previewable @State var period: ReportPeriod?
    @Previewable @State var filter = OwnTaskList.Filter.all
    @Previewable @State var chosen: UUID?
    if let container = ModelContainer.sample {
        TaskReportView(
            context: container.mainContext, now: Date(timeIntervalSince1970: 1_768_466_490), period: $period,
            filter: $filter, workspaceID: .constant(nil), projectID: .constant(nil), chosen: $chosen, open: { _ in },
        )
        .frame(width: 650, height: 500)
    }
}
