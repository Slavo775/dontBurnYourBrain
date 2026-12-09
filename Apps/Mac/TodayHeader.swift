import AppKit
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
/// ``ShownDay`` holds the day they choose.
struct PlanDayButtons: ToolbarContent {
    @Binding var shown: ShownDay
    let now: Date
    let isNarrow: Bool
    let onPlan: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup {
            if shown.laterDay(at: now, in: .current) != nil {
                Button {
                    press(.today)
                } label: {
                    label(Text("Today"), systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("t")
                .id(isNarrow)
            } else {
                Button {
                    press(.planNextWeekday)
                } label: {
                    let next = DayPlan.nextWeekday(after: now, in: .current)
                    let title = DayPlan.nextWeekdayName(after: now, in: .current) == .tomorrow
                        ? Text("Plan tomorrow") : Text("Plan \(next.formatted(.dateTime.weekday(.wide)))")
                    label(title, systemImage: "calendar.badge.plus")
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                // A new item when the width changes, since the toolbar keeps an item's first label.
                .id(isNarrow)
            }
            Button("Next day", systemImage: "chevron.right") {
                press(.nextDay)
            }
            .keyboardShortcut(.rightArrow)
        }
    }

    /// Takes the `button`'s intent at the moment it is pressed, or the → key's
    /// when that pressed it. Each but "Today" shows the timeline.
    private func press(_ button: ShownDay.Intent) {
        // SwiftUI takes ⌘→ and ⇧⌘→ alike for whichever of the two shortcuts it finds
        // first, and that changes as the plan button comes and goes. So the key's Shift decides.
        var intent = button
        if let key = NSApp.currentEvent, key.type == .keyDown, key.specialKey == .rightArrow {
            intent = ShownDay.Intent(rightArrowWithShift: key.modifierFlags.contains(.shift))
        }
        guard shown.press(intent, at: now, in: .current), intent != .today else { return }
        onPlan()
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
            // The name VoiceOver reads, the same as History's switch for a past day.
            Picker("Timeline or list", selection: $showsList) {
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

/// The date under the title of the day shown at `now`: "Thursday,
/// 10 December", or "10 December" when the title is the weekday already.
func daySubtitle(of day: Date, now: Date) -> String {
    let date = Date.FormatStyle.dateTime.day().month(.wide)
    let isWeekday = DayPlan.name(of: day, now: now, in: .current) == .weekday
    return day.formatted(isWeekday ? date : date.weekday(.wide))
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
                let read = try await calendars.days(in: bounds, calendar: .current).first
                // A newer reading took over while this one waited, and writes its own day.
                guard !Task.isCancelled else { return }
                meetings = read
            } catch {
                guard !Task.isCancelled else { return }
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                    .error("Could not read a later day's meetings: \(error.localizedDescription)")
                meetings = nil
            }
        }
    }
}
