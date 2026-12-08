import DontBurnCore
import SwiftUI

// Today's header: the day buttons and the Timeline/List switch.

/// Today's day buttons: "Plan tomorrow", or "Plan Monday" from Friday to
/// Sunday, while it shows today, and "Today" back while it shows a later
/// day, then › a day on. Each calls `onPlan`, so Today shows the timeline.
struct PlanDayButtons: ToolbarContent {
    @Binding var laterDay: Date?
    let now: Date
    let onPlan: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup {
            let shown = laterDay.flatMap { isLater($0, than: now) ? $0 : nil }
            if shown != nil {
                Button("Today") {
                    laterDay = nil
                }
            } else {
                let next = DayPlan.nextWeekday(after: now, in: .current)
                Button {
                    laterDay = next
                    onPlan()
                } label: {
                    if Calendar.current.isDateInTomorrow(next) {
                        Text("Plan tomorrow")
                    } else {
                        Text("Plan \(next.formatted(.dateTime.weekday(.wide)))")
                    }
                }
            }
            Button("Next day", systemImage: "chevron.right") {
                laterDay = MeetingDay.bounds(ofDayContaining: shown ?? now, in: .current).end
                onPlan()
            }
        }
    }
}

/// Today's Timeline/List switch. In a narrow window it shows icons in place
/// of the words, so it keeps its place beside the day's buttons instead of
/// going to the toolbar's overflow. VoiceOver reads the words either way.
struct TimelineListSwitch: ToolbarContent {
    @Binding var showsList: Bool
    let isNarrow: Bool

    var body: some ToolbarContent {
        ToolbarItem {
            Picker("Show", selection: $showsList) {
                segment("Timeline", systemImage: "calendar.day.timeline.left").tag(false)
                segment("List", systemImage: "list.bullet").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // A new control when the width changes, since the toolbar keeps a control's first segments.
            .id(isNarrow)
        }
    }

    @ViewBuilder
    private func segment(_ title: LocalizedStringKey, systemImage: String) -> some View {
        if isNarrow {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .help(Text(title))
        } else {
            Text(title)
        }
    }
}
