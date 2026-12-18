import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// History: a week or a month as a chart and totals, with a switch between
/// them and Export…. A day shows in Today, see ``DayView``.
struct HistoryView: View {
    let context: ModelContext
    let fixedTime: Date?
    /// Opens Today on a day, for a click on a day's bar in Week.
    let openDay: (Date) -> Void

    @State private var range: HistoryRange
    @State private var exportFailed = false

    /// History on the current week, or with `span` on the current month.
    init(
        context: ModelContext, fixedTime: Date?, span: HistoryRange.Span = .week, openDay: @escaping (Date) -> Void,
    ) {
        self.context = context
        self.fixedTime = fixedTime
        self.openDay = openDay
        _range = State(initialValue: HistoryRange(span, containing: fixedTime ?? .now, calendar: .current))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // In the page, as Report mode's period, so the toolbar fits the smallest window. Above
            // every state of the page, so an empty range or a failed read never hides it.
            Picker("Show", selection: spanChoice) {
                Text("Week").tag(HistoryRange.Span.week)
                Text("Month").tag(HistoryRange.Span.month)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
            TimeOffReader(context: context, interval: shownInterval) { timeOff, meetings in
                RangeView(
                    context: context, fixedTime: fixedTime, range: $range, timeOff: timeOff, meetings: meetings,
                    open: open,
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Keeps the smallest window at 601 pt with the 210 pt sidebar, as Today does.
        .frame(minWidth: 391)
        .toolbar {
            // Apart from previous and next, which the shown view adds after it.
            ToolbarItem {
                Button("Export…", systemImage: "square.and.arrow.up") {
                    export()
                }
                .help(exportHelp)
            }
            ToolbarSpacer(.fixed)
        }
        .alert("The file could not be saved", isPresented: $exportFailed) {
            Button("OK") {}
        }
    }

    /// What Export… saves, as its tooltip.
    private var exportHelp: Text {
        switch range.span {
        case .week: Text("Save this week's entries as a CSV file")
        case .month: Text("Save this month's entries as a CSV file")
        }
    }

    /// Week or Month, each opening on the current one.
    private var spanChoice: Binding<HistoryRange.Span> {
        Binding(get: { range.span }, set: { span in
            range = HistoryRange(span, containing: fixedTime ?? .now, calendar: .current)
        })
    }

    /// Opens a bar: a week's day, today's or an earlier one, in Today, and a month's week in Week.
    private func open(_ bar: RangeTotals.Bar) {
        switch range.span {
        case .week:
            // A bar after now is disabled.
            if bar.start < fixedTime ?? .now {
                openDay(bar.start)
            }
        case .month:
            range = HistoryRange(.week, containing: bar.start, calendar: .current)
        }
    }

    /// The week or the month shown.
    private var shownInterval: DateInterval {
        DateInterval(start: range.start, end: range.end)
    }

    /// Asks where to save the shown range's entries as CSV, then writes them there once.
    private func export() {
        let calendar = Calendar.current
        let interval = shownInterval
        let text: String
        do {
            let entries = try EntryExport.entries(startingIn: interval, in: context, now: fixedTime ?? .now)
            text = EntryExport.csv(entries, timeZone: calendar.timeZone)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "export")
                .error("Could not read the entries to export: \(error.localizedDescription)")
            exportFailed = true
            return
        }
        saveCSV(text, named: Self.fileName(for: interval, calendar: calendar)) {
            exportFailed = true
        }
    }

    /// `2026-01-12–2026-01-18.csv`.
    static func fileName(for interval: DateInterval, calendar: Calendar) -> String {
        let format = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        return "\(interval.start.formatted(format))–\(interval.end.addingTimeInterval(-1).formatted(format)).csv"
    }
}

/// Asks where to save `text`, a CSV file, starting on the file name `name`,
/// then writes it there once as UTF-8, or calls `failed` when it could not.
///
/// The panel opens in the folder of `-DontBurnExportFolder <path>`, for
/// checks that keep their files in a temporary folder, otherwise where the
/// panel chooses. Only an absolute path to an existing folder.
@MainActor
func saveCSV(_ text: String, named name: String, failed: @escaping @MainActor () -> Void) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = name
    panel.directoryURL = DontBurnApp.launchFolder("DontBurnExportFolder")
    let save = { (response: NSApplication.ModalResponse) in
        guard response == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "export")
                .error("Could not write the export: \(error.localizedDescription)")
            failed()
        }
    }
    // A sheet on the window, so the panel stays with it and never opens behind
    // another app. Without a key window, as when the press came from an
    // accessibility client, the panel stands on its own.
    if let window = NSApp.keyWindow {
        panel.beginSheetModal(for: window, completionHandler: save)
    } else {
        panel.begin(completionHandler: save)
    }
}

#Preview("Week") {
    if let container = ModelContainer.sample {
        HistoryView(context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490)) { _ in }
            .frame(width: 700, height: 600)
    }
}

#Preview("Month") {
    if let container = ModelContainer.sample {
        HistoryView(
            context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), span: .month,
        ) { _ in }
            .frame(width: 700, height: 600)
    }
}
