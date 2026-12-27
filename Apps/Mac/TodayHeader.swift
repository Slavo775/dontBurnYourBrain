import AppKit
import DontBurnCore
import os
import SwiftUI

// Today's header, the day buttons, their keys and the Timeline/List switch, and the day it shows.

/// Today's day buttons: "Plan tomorrow", or "Plan Monday" from Friday to
/// Sunday, while it shows today, and a plain "Back to today" while it shows
/// another day, then ‹ a day back and › a day on, whose tooltips and
/// VoiceOver names say the day they go to. Each press goes through
/// ``DayPress``. Their keys are ``DayKeys``. In a narrow window "Plan
/// tomorrow" and "Back to today" show icons in place of the words, as
/// ``TimelineListSwitch`` does, so the switch and Add entry stay in the
/// toolbar down to the smallest window.
/// ``ShownDay`` holds the day they choose.
struct PlanDayButtons: ToolbarContent {
    /// What makes "Plan tomorrow" another toolbar item.
    private struct PlanButtonID: Hashable {
        let isNarrow: Bool
        let next: Date
    }

    let shown: ShownDay
    let press: DayPress
    /// The time the toolbar was drawn at, for the buttons and their names.
    let now: Date
    let isNarrow: Bool

    var body: some ToolbarContent {
        ToolbarItemGroup {
            if shown.kind(at: now, in: .current) != .today {
                Button {
                    press(.today)
                } label: {
                    // An action, never a selected day, so its words say where it goes.
                    label(Text("Back to today"), systemImage: "arrow.uturn.backward")
                }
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
                // A new item when the width or the day it names changes, since the toolbar keeps an item's first label.
                .id(PlanButtonID(isNarrow: isNarrow, next: DayPlan.nextWeekday(after: now, in: .current)))
            }
        }
        // Apart, so the arrows share no capsule with the button above, whose icon
        // would read as one of them in a narrow window.
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            stepButton(.previousDay, systemImage: "chevron.left") { Text("Previous day, \($0)") }
            stepButton(.nextDay, systemImage: "chevron.right") { Text("Next day, \($0)") }
        }
    }

    /// ‹ or ›, an icon at every width, whose tooltip and VoiceOver name,
    /// `name` of the day it goes to, say where it goes, such as "Previous
    /// day, Wednesday 9 December".
    private func stepButton(
        _ intent: ShownDay.Intent, systemImage: String, name: (String) -> Text,
    ) -> some View {
        let target = shown.target(of: intent, at: now, in: .current) ?? now
        let title = name(target.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        return Button {
            press(intent)
        } label: {
            Label {
                title
            } icon: {
                Image(systemName: systemImage)
            }
            .labelStyle(.iconOnly)
        }
        .help(title)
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

/// What a day button or key does with its intent: it takes it on the shown
/// day at the moment it is pressed, and passes it on to ``DayOpening``, which
/// says whether the day reached shows its timeline.
struct DayPress {
    @Binding var shown: ShownDay
    @Binding var opening: DayOpening
    /// The frozen clock of `-DontBurnFixedTime`, or `nil` for the live one.
    let fixedTime: Date?

    func callAsFunction(_ intent: ShownDay.Intent) {
        // The clock at the press, never at a draw: a key keeps the action it had when it first showed, and
        // a button the time of the toolbar's last draw, so after midnight either could still hold yesterday.
        let now = fixedTime ?? .now
        guard shown.press(intent, at: now, in: .current) else { return }
        opening.press(intent, reaching: shown.kind(at: now, in: .current))
    }
}

/// The day buttons' keys, which work with Keyboard navigation off too: ⌘T
/// back to today, ⌘← a day back, ⌘→ a day on and ⇧⌘→ the next weekday's
/// plan. Each is always there and does nothing where its button is not
/// offered, see ``DontBurnCore/ShownDay/press(_:at:in:)``. Hidden buttons in
/// the page rather than shortcuts on ``PlanDayButtons``: after ⇧⌘L opened
/// Time review and a click on "Back to" came back, the toolbar's ⌘T never
/// reached its button, while a shortcut in the page did.
struct DayKeys: ViewModifier {
    let press: DayPress

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                key(.today).keyboardShortcut("t")
                key(.previousDay).keyboardShortcut(.leftArrow)
                key(.nextDay).keyboardShortcut(.rightArrow)
                key(.planNextWeekday).keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
            }
            .hidden()
        }
    }

    private func key(_ intent: ShownDay.Intent) -> some View {
        Button {
            // SwiftUI takes ⌘→ and ⇧⌘→ alike for whichever of the two shortcuts it finds first. So the
            // key's Shift decides.
            if let key = NSApp.currentEvent, key.type == .keyDown, key.specialKey == .rightArrow {
                press(ShownDay.Intent(rightArrowWithShift: key.modifierFlags.contains(.shift)))
            } else {
                press(intent)
            }
        } label: {
            EmptyView()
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
            // The name VoiceOver reads.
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

/// The shown day at the top of Today, over the timeline, the list and
/// "Nothing tracked": its date in large type, such as "Thursday, 10
/// December", with "Yesterday", "Today" or "Tomorrow" beside it in the
/// accent colour. Any other day has no such word. When one line does not
/// fit, the word goes under the date, so the date keeps its size in a
/// narrow window.
struct DayHeading: View {
    let day: Date
    let now: Date

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                date
                relativeWord
            }
            VStack(alignment: .leading, spacing: 0) {
                date
                relativeWord
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var date: some View {
        Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .font(.largeTitle.weight(.bold))
    }

    @ViewBuilder
    private var relativeWord: some View {
        switch DayPlan.name(of: day, now: now, in: .current) {
        case .yesterday: Text("Yesterday").font(.largeTitle.weight(.semibold)).foregroundStyle(.tint)
        case .today: Text("Today").font(.largeTitle.weight(.semibold)).foregroundStyle(.tint)
        case .tomorrow: Text("Tomorrow").font(.largeTitle.weight(.semibold)).foregroundStyle(.tint)
        case .weekday: EmptyView()
        }
    }
}

/// The window's name for the day Today shows at `now`: "Yesterday",
/// "Today", "Tomorrow", or the weekday's name for any other day, such as
/// "Saturday". The toolbar leaves it out, since ``DayHeading`` names the
/// day. See ``DayPlan/name(of:now:in:)``.
func dayTitle(of day: Date, now: Date) -> Text {
    switch DayPlan.name(of: day, now: now, in: .current) {
    case .yesterday: Text("Yesterday")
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

#Preview("Day heading") {
    // The sample data's Thursday: an earlier day, yesterday, today, tomorrow and a later day, wide and narrow.
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    VStack(alignment: .leading, spacing: 12) {
        ForEach([-3, -1, 0, 1, 3], id: \.self) { days in
            DayHeading(day: now.addingTimeInterval(Double(days) * 86400), now: now)
        }
        DayHeading(day: now.addingTimeInterval(86400), now: now)
            .frame(width: 391)
    }
    .frame(width: 700)
}
