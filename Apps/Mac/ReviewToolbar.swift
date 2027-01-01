import DontBurnCore
import SwiftUI

/// Time review's toolbar: the prototype's sentence about rounding, where the
/// toolbar has room for it, then the day with ‹ and › beside it, up to today.
struct ReviewToolbar: ToolbarContent {
    @Binding var day: Date
    let now: Date
    /// Whether the rows are narrow, so the sentence stands above them instead.
    let isNarrow: Bool

    var body: some ToolbarContent {
        // The prototype's subtitle at the right of the header, as plain text. With narrow rows the
        // toolbar has no room for it beside the day's buttons, so it stands above the rows.
        if !isNarrow {
            ToolbarItem {
                Text("Rounding and breaks follow each workspace")
                    .foregroundStyle(Color.muted)
                    .fixedSize()
                    .padding(.trailing, 8)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarItemGroup {
            Button("Previous day", systemImage: "chevron.left") {
                day = DayLog.day(before: day, calendar: .current)
            }
            DatePicker(
                "Day",
                selection: Binding(get: { day }, set: { day = Calendar.current.startOfDay(for: $0) }),
                in: ...now,
                displayedComponents: .date,
            )
            .labelsHidden()
            Button("Next day", systemImage: "chevron.right") {
                if let next = TimeReview.day(after: day, now: now, calendar: .current) {
                    day = next
                }
            }
            .disabled(TimeReview.day(after: day, now: now, calendar: .current) == nil)
        }
    }
}
