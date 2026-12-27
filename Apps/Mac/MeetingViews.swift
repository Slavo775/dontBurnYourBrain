import DontBurnCore
import os
import SwiftData
import SwiftUI

// The panels' meeting parts. Each reads today's meetings from the calendars
// in the environment, and is left out while there are none to read: no
// calendar counts, the permission is not allowed, or there is no local
// store. Meeting titles are shown, never logged. The meetings of a
// workspace that is off do not count here, see ``DayOff/counted(_:)``.

/// Under "Nothing running": "Free until 11:30", or "Free for the rest of the
/// day". Left out while a meeting is under way.
struct FreeTimeLine: View {
    /// The moment it is read at.
    let now: Date
    /// Today's time off, whose workspaces' meetings leave the time free.
    var dayOff = DayOff()

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        // Nothing at all without free time, so the title above keeps its place.
        if let free = dayOff.counted(calendars?.today)?.freeTime(at: now) {
            Group {
                switch free {
                case let .until(end): Text("Free until \(timeOfDay(end))")
                case .restOfDay: Text("Free for the rest of the day")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
        }
    }
}

/// The compact panel's footer: today's tracked time, or while a block runs
/// the next meeting, planned block or planned break in its place, see ``FooterNext``, as the
/// prototype draws it: "Next: Sprint sync at 11:30". One line, cut in the
/// middle, so the time stays and the panel never widens.
struct PanelFooter: View {
    let tracked: String
    let countdown: Countdown

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        Group {
            switch FooterNext(
                at: countdown.now, while: countdown.state, meetings: countdown.dayOff.counted(calendars?.today),
                planned: countdown.plan?.offeredItem,
            ) {
            case let .meeting(next):
                Text("Next: \(next.title.shownName) at \(timeOfDay(next.start))")
                    .truncationMode(.middle)
            case let .planned(block, isDue: true):
                Text("Due now: \(block.workspace?.name.shownName ?? "") block")
                    .truncationMode(.middle)
            case let .planned(block, isDue: false):
                Text("Next: \(block.workspace?.name.shownName ?? "") block at \(timeOfDay(block.plannedStart))")
                    .truncationMode(.middle)
            case let .plannedBreak(plannedBreak, isDue: true):
                Text("Due now: \(plannedBreak.breakName)")
                    .truncationMode(.middle)
            case let .plannedBreak(plannedBreak, isDue: false):
                Text("Next: \(plannedBreak.breakName) at \(timeOfDay(plannedBreak.plannedStart))")
                    .truncationMode(.middle)
            case nil:
                Text("Today: \(tracked) tracked")
            }
        }
        .lineLimit(1)
        .foregroundStyle(Color.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 16)
        .overlay(alignment: .top) {
            Color.line.frame(height: 1)
        }
    }
}

/// In the custom block form: "A meeting starts at 11:30" when a block of
/// `minutes` from `now` runs into a meeting. It only tells.
struct MeetingNote: View {
    let now: Date
    let minutes: Int
    /// Today's time off, whose workspaces' meetings are left out.
    var dayOff = DayOff()

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        if let meeting = dayOff.counted(calendars?.today)?.meeting(startingInBlockFrom: now, minutes: minutes) {
            Text("A meeting starts at \(timeOfDay(meeting.start))")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The expanded panel's "Today", under the four actions: the running block,
/// the meetings and the planned blocks and breaks still ahead, each with its
/// start and its length. A click on a planned item starts it. A meeting that
/// has not started offers "Count for Acme", and a counted one "Remove from
/// tracked time", which asks first in place of the list, each in its menu
/// and as a VoiceOver action, see ``MeetingOffers``. One that is neither
/// added nor counted offers "Not going", and "Not going to any" when it
/// repeats, there too. A meeting he is not going to is left out, and is
/// taken back from Today. The planned item the plan line above shows is left
/// out too, see ``DuePlan/panelToday(_:isRunning:hasWorkspaces:)``. At most
/// ``PanelFit/todayLimit`` rows, or fewer with a "+N more" row that opens
/// the window on Today when the panel would pass its cap, see ``PanelFit``.
/// Left out with neither a calendar to read nor a planned item to list.
struct PanelTodayList: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    /// The sessions, whose trackers the new-month prompt's picker offers, or `nil` for a preview.
    var sessions: SessionColumn?
    /// Opens the window on Today, for the "+N more" row.
    var openToday: () -> Void = {}

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(\.trackers) private var trackers
    @Environment(\.panelFit) private var fit
    /// The meeting whose removal from tracked time waits for a yes, or `nil`.
    @State private var removing: TrackedMeeting?

    /// How tall a row is, the "+N more" row too.
    static let rowHeight: CGFloat = 46

    var body: some View {
        let today = calendars?.today
        let hasPlan = countdown.plan.map { !$0.ahead.isEmpty || !$0.breaksAhead.isEmpty } ?? false
        if let context = countdown.context, today != nil || hasPlan {
            let rows = shown(ahead(today: today, choices: calendars?.choices ?? CalendarChoices([]), in: context))
            // Without a calendar, left out too when the plan line shows the only planned item.
            if today != nil || !rows.isEmpty {
                list(rows, in: context)
            }
        }
    }

    /// The group title and the rows, as the prototype's `m-ev` rows, which bring their own room.
    private func list(_ rows: [DayTimeline.Row], in context: ModelContext) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Today")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.muted)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            Group {
                if let removing {
                    PanelRemoveQuestion(tracked: removing) {
                        self.removing = nil
                        MeetingActions.remove(removing, context: context, calendars: calendars, at: countdown.now) {
                            countdown.reschedule()
                        }
                    } cancel: {
                        self.removing = nil
                    }
                } else if rows.isEmpty {
                    Text("No more meetings today")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        .padding(.vertical, 5)
                } else {
                    let limit = fit.todayRows ?? PanelFit.todayLimit
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows.prefix(limit)) { row in
                            switch row {
                            case let .item(item):
                                PanelTodayRow(item: item, actions: actions(in: context))
                            case let .planned(block):
                                PanelPlannedRow(item: .block(block), countdown: countdown, navigation: navigation)
                            case let .plannedBreak(plannedBreak):
                                PanelPlannedRow(
                                    item: .plannedBreak(plannedBreak), countdown: countdown, navigation: navigation,
                                )
                            }
                        }
                        if fit.todayRows != nil, rows.count > limit {
                            PanelMoreRow(count: rows.count - limit, open: openToday)
                        }
                    }
                    .panelRows(\.today, count: rows.count, height: Self.rowHeight, spacing: 0)
                }
            }
        }
    }

    /// `rows` without the planned item the plan line above shows.
    private func shown(_ rows: [DayTimeline.Row]) -> [DayTimeline.Row] {
        countdown.plan?.panelToday(
            rows, isRunning: countdown.panel != nil, hasWorkspaces: !countdown.workspaces.isEmpty,
        ) ?? rows
    }

    /// The meeting steps of the panel on the store of `context`: count, and
    /// remove after the question in place of the list. A meeting ahead is
    /// never over, so it is never added here, and its menu stands in for
    /// the keys' question. So the panel has no form "Add as meeting", and
    /// since nothing logs a meeting without it, an add would end after the
    /// new-month prompt on the issue page.
    private func actions(in context: ModelContext) -> MeetingActions {
        MeetingActions(
            context: context, calendars: calendars, writesSince: trackers?.writesTime.since, now: { countdown.now },
            confirm: { removing = $0 }, ask: { _, _ in },
            prompt: { picking in
                if let sessions {
                    navigation.openMeetingsIssuePicker(picking, sessions: sessions)
                }
            },
            form: { _, _, _ in },
            onChange: { countdown.reschedule() },
        )
    }

    /// What is still ahead at the countdown's moment, the planned blocks and
    /// breaks too, or nothing once the reason it could not be read is logged.
    private func ahead(today: MeetingDay?, choices: CalendarChoices, in context: ModelContext) -> [DayTimeline.Row] {
        let now = countdown.now
        do {
            return try DayTimeline(
                day: now, entries: [], meetings: today ?? MeetingDay(now, in: .current, events: [], choices: choices),
                choices: choices, in: context, now: now, calendar: .current, workingHours: countdown.workingHours.hours,
            ).rows(ahead: now, planned: countdown.plan?.ahead ?? [], breaks: countdown.plan?.breaksAhead ?? [])
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                .error("Could not read today's timeline: \(error.localizedDescription)")
            return []
        }
    }
}

/// Under the shortened "Today": "+3 more" and a chevron, which opens the
/// window on Today, as the prototype's `m-link` opens more, muted like the
/// rows' times. One VoiceOver button.
private struct PanelMoreRow: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 2) {
                Text("+\(count) more")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.muted)
            .frame(maxWidth: .infinity, minHeight: PanelTodayList.rowHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) more today, open Today")
    }
}

/// One row of the panel's "Today", as the prototype's `m-ev`: the start, a
/// bar in the workspace's color or grey for a meeting, the title over what it
/// is, and the length. Times are muted at 12 pt, the title at 13 pt. A
/// meeting's steps and marks are in its context menu, its VoiceOver actions
/// and a muted "⋯", see ``AddMeeting/more(_:)``, as a labelled button would
/// leave the title too little room.
private struct PanelTodayRow: View {
    let item: DayTimeline.Item
    let actions: MeetingActions

    var body: some View {
        HStack(spacing: 10) {
            Text(timeOfDay(item.start))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Color.muted)
                .fixedSize()
                // One column, so the bars line up.
                .frame(minWidth: 40, alignment: .leading)
            RoundedRectangle(cornerRadius: 2)
                .fill(item.barColor)
                .frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title)
                    .fontWeight(.semibold)
                item.panelDetail
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            // Before the length, so the lengths of every row stay in one column.
            if button != nil || attendance != nil {
                AddMeeting.more { menuItems }
            }
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Color.muted)
                .fixedSize()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .contextMenu { menuItems }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
        .accessibilityActions {
            attendance?.actions
            button?.actions
        }
    }

    /// The steps of a meeting that offers one, or `nil`.
    private var button: AddMeeting? {
        item.offer.flatMap { AddMeeting($0, actions: actions) }
    }

    /// The marks of a meeting that offers one, or `nil`.
    private var attendance: MeetingAttendance? {
        MeetingAttendance(item, actions: actions)
    }

    /// The steps, then the marks apart, as the menu lists them.
    private var menuItems: some View {
        AddMeeting.menuItems(button, attendance)
    }
}

extension CalendarConnection {
    /// The sample calendars, both counted, read at the previews' time, for
    /// previews, or `nil` without a local store.
    static func preview(for container: ModelContainer?) -> CalendarConnection? {
        ModelContainer.sampleFolders(for: container).map {
            SampleData.calendarConnection(access: .allowed, context: $0.mainContext, calendar: .current) {
                Date(timeIntervalSince1970: 1_768_466_490)
            }
        }
    }
}

@MainActor
private func meetingsPreview(_ scenario: TimerScenario) -> some View {
    let countdown = Countdown.preview(scenario)
    let calendars = CalendarConnection.preview(for: .sample)
    return VStack(alignment: .leading, spacing: 20) {
        FreeTimeLine(now: countdown.now.addingTimeInterval(-15 * 60))
        MeetingNote(now: countdown.now, minutes: 120)
        PanelTodayList(countdown: countdown, navigation: PanelNavigation())
        PanelFooter(tracked: "1:42", countdown: countdown)
    }
    .padding(22)
    .frame(width: 320, alignment: .leading)
    .panelSurface()
    .environment(calendars)
    .task {
        // A preview that cannot read them shows no meetings, so failing is fine here.
        try? await calendars?.reload()
    }
}

#Preview("Meetings") {
    meetingsPreview(.running)
}
