import DontBurnCore
import SwiftUI

// What Today's list says: each row as VoiceOver reads it, and the line of
// an empty day.

extension DayListView {
    /// What VoiceOver reads of `row`, worded as its timeline item. Free time
    /// is read whole, as its row shows it, and not part by part as the
    /// timeline draws it: "7 hrs, 15 min free, from 16:45 to the end of the day".
    func spokenLabel(of row: DayList.Row) -> Text {
        switch row.kind {
        case let .item(item):
            var label = item.spokenStatusLabel
            if dayReview?.entryLog(for: item)?.isLogged == true {
                label = Text("\(label), logged")
            }
            // An entry's whole note at the end, as its row shows it and as the timeline says it.
            guard case let .entry(entry) = item.kind, let note = entry.shownNote else { return label }
            return Text("\(label), \(note)")
        case let .planned(item):
            let interval = item.plannedInterval
            switch item {
            case let .block(block):
                let isMissed = item.isMissed(at: now)
                return plannedSpokenLabel(block, from: interval.start, to: interval.end, isMissed: isMissed)
            case let .plannedBreak(plannedBreak):
                return plannedBreakSpokenLabel(plannedBreak, from: interval.start, to: interval.end)
            }
        case let .pastPlanned(block):
            return plannedSpokenLabel(
                block.block, from: block.interval.start, to: block.interval.end, isMissed: block.isMissed,
            )
        case let .offHours(off):
            let name = off.workspace?.name.shownName ?? String(localized: "Every workspace")
            let hours = offHoursText(DateInterval(start: off.start, end: off.end), in: list.bounds)
            return Text(verbatim: String(AttributedString(localized: "**\(name) out of office** \(hours)").characters))
        case let .free(opening):
            return freeWords(opening.interval, endsTheDay: opening.endsTheDay)
        }
    }

    /// The line of an empty day, with its weekday: "Nothing planned for
    /// Thursday. Draw on the timeline." or "Nothing tracked on Monday."
    func emptyLine(_ empty: DayList.Empty) -> String {
        let weekday = list.bounds.start.formatted(.dateTime.weekday(.wide))
        return switch empty {
        case .nothingPlanned: String(localized: "Nothing planned for \(weekday). Draw on the timeline.")
        case .nothingTracked: String(localized: "Nothing tracked on \(weekday).")
        }
    }
}
