import DontBurnCore
import os
import SwiftUI

// Today's header, the day buttons and the Timeline/List switch, and the day it shows.

/// Today's day buttons: "Plan tomorrow", or "Plan Monday" from Friday to
/// Sunday, while it shows today, and "Today" back while it shows a later
/// day, then › a day on. Each calls `onPlan`, so Today shows the timeline.
/// Their keys work with Keyboard navigation off too: ⇧⌘→ plans the next
/// weekday, ⌘→ goes a day on, and ⌘T goes back to today. In a narrow window
/// they show icons in place of the words, as ``TimelineListSwitch`` does, so
/// the switch and Add entry stay in the toolbar down to the smallest window.
struct PlanDayButtons: ToolbarContent {
    @Binding var laterDay: Date?
    let now: Date
    let isNarrow: Bool
    let onPlan: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup {
            let shown = laterDay.flatMap { isLater($0, than: now) ? $0 : nil }
            if shown != nil {
                Button {
                    laterDay = nil
                } label: {
                    label(Text("Today"), systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("t")
                .id(isNarrow)
            } else {
                let next = DayPlan.nextWeekday(after: now, in: .current)
                Button {
                    laterDay = next
                    onPlan()
                } label: {
                    let title = DayPlan.nextWeekdayName(after: now, in: .current) == .tomorrow
                        ? Text("Plan tomorrow") : Text("Plan \(next.formatted(.dateTime.weekday(.wide)))")
                    label(title, systemImage: "calendar.badge.plus")
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                // A new item when the width changes, since the toolbar keeps an item's first label.
                .id(isNarrow)
            }
            Button("Next day", systemImage: "chevron.right") {
                // Read when pressed: the shortcut can keep an action from an earlier day.
                let from = laterDay.flatMap { isLater($0, than: now) ? $0 : nil } ?? now
                laterDay = MeetingDay.bounds(ofDayContaining: from, in: .current).end
                onPlan()
            }
            .keyboardShortcut(.rightArrow)
        }
    }

    /// `title`, or its icon alone in a narrow window, with `title` as its help.
    @ViewBuilder
    private func label(_ title: Text, systemImage: String) -> some View {
        if isNarrow {
            Label {
                title
            } icon: {
                Image(systemName: systemImage)
            }
            .labelStyle(.iconOnly)
            .help(title)
        } else {
            title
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

/// Today's title for the day it shows at `now`: "Today", "Tomorrow", or the
/// weekday's name for a later day, such as "Saturday". See ``DayPlan/name(of:now:in:)``.
func dayTitle(of day: Date, now: Date) -> Text {
    switch DayPlan.name(of: day, now: now, in: .current) {
    case .today: Text("Today")
    case .tomorrow: Text("Tomorrow")
    case .weekday: Text(day.formatted(.dateTime.weekday(.wide)))
    }
}

/// Whether `day` lies after the day that holds `now`.
func isLater(_ day: Date, than now: Date) -> Bool {
    day >= MeetingDay.bounds(ofDayContaining: now, in: .current).end
}

extension MeetingDay {
    /// The meetings and Out of office entries of the day that holds `day`:
    /// `today` or `later`, as the calendars last gave them, when it is
    /// theirs, otherwise none, as without a calendar.
    static func shown(on day: Date, today: MeetingDay?, later: MeetingDay?) -> MeetingDay {
        let bounds = bounds(ofDayContaining: day, in: .current)
        return [today, later].compactMap(\.self).first { $0.bounds == bounds }
            ?? MeetingDay(day, in: .current, events: [], choices: CalendarChoices([]))
    }
}

/// Reads the meetings of a later day Today plans into `meetings`, and again
/// at each change of the calendars, as today's follow them. With no
/// calendar, or none that counts, the day has none.
struct LaterMeetings: ViewModifier {
    /// The later day, or `nil` while Today shows today.
    let day: Date?
    @Binding var meetings: MeetingDay?

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    /// What a new reading waits for: another day, or another reading of the calendars.
    private struct Reading: Equatable {
        let day: Date?
        let readings: Int?
    }

    func body(content: Content) -> some View {
        content.task(id: Reading(day: day, readings: calendars?.readings)) {
            guard let day, let calendars else { return }
            do {
                let bounds = MeetingDay.bounds(ofDayContaining: day, in: .current)
                meetings = try await calendars.days(in: bounds, calendar: .current).first
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                    .error("Could not read a later day's meetings: \(error.localizedDescription)")
                meetings = nil
            }
        }
    }
}
