import DontBurnCore
import SwiftUI

// An entry's context menu in Today's list, apart from DayListView.swift to
// keep that file under the file length limit.

extension DayListView {
    /// An entry's context menu: Edit…, Split… and Delete…, then "Log to
    /// KEY…" where the day's review offers `log`.
    @ViewBuilder
    func entryMenu(_ entry: TimeEntry, log: TimeReview.EntryLog?) -> some View {
        Button("Edit…") { entries.edit(entry) }
        Button("Split…") { entries.split(entry) }
            .disabled(EntryEditor.isNoteOnly(entry) || EntryEditor.splitTimes(for: entry, calendar: .current) == nil)
        Button("Delete…", role: .destructive) { entries.delete(entry) }
            .disabled(EntryEditor.isNoteOnly(entry))
        if let log, let dayReview {
            Divider()
            dayReview.logButton(log)
        }
    }
}
