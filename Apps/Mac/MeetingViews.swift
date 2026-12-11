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
/// and as a VoiceOver action, see ``MeetingOffers``. Left out with neither a
/// calendar to read nor a planned item ahead.
struct PanelTodayList: View {
    let countdown: Countdown
    let navigation: PanelNavigation

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    /// The meeting whose removal from tracked time waits for a yes, or `nil`.
    @State private var removing: TrackedMeeting?

    // ponytail: a fixed cut, with no "more" row. The window shows the whole day.
    /// The most rows shown, so the timer's column keeps its height.
    private static let rowLimit = 5

    var body: some View {
        let today = calendars?.today
        let hasPlan = countdown.plan.map { !$0.ahead.isEmpty || !$0.breaksAhead.isEmpty } ?? false
        if let context = countdown.context, today != nil || hasPlan {
            // The prototype's group title and its `m-ev` rows, which bring their own room.
            VStack(alignment: .leading, spacing: 0) {
                Text("Today")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.muted)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                let rows = ahead(today: today, choices: calendars?.choices ?? CalendarChoices([]), in: context)
                if let removing {
                    PanelRemoveQuestion(tracked: removing) {
                        self.removing = nil
                        MeetingActions.remove(removing, context: context, at: countdown.now) { countdown.reschedule() }
                    } cancel: {
                        self.removing = nil
                    }
                } else if rows.isEmpty {
                    Text("No more meetings today")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        .padding(.vertical, 5)
                } else {
                    ForEach(rows.prefix(Self.rowLimit)) { row in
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
                }
            }
        }
    }

    /// The meeting steps of the panel on the store of `context`: count, and
    /// remove after the question in place of the list. A meeting ahead is
    /// never over, so it is never added here, and its menu stands in for
    /// the keys' question.
    private func actions(in context: ModelContext) -> MeetingActions {
        MeetingActions(
            context: context, now: { countdown.now }, confirm: { removing = $0 }, ask: { _, _ in },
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

/// One row of the panel's "Today", as the prototype's `m-ev`: the start, a
/// bar in the workspace's color or grey for a meeting, the title over what it
/// is, and the length. Times are muted at 12 pt, the title at 13 pt. A
/// meeting's steps are in its context menu, its VoiceOver actions and
/// ``AddMeeting/more``, as a labelled button would leave the title too little room.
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
            button?.more
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Color.muted)
                .fixedSize()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .contextMenu { button?.menuItems }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
        .accessibilityActions { button?.actions }
    }

    /// The steps of a meeting that offers one, or `nil`.
    private var button: AddMeeting? {
        item.offer.flatMap { AddMeeting($0, actions: actions) }
    }
}

extension DayTimeline.Item {
    /// The meeting's title, or the workspace's name.
    var title: String {
        switch kind {
        case let .meeting(meeting): meeting.title.shownName
        case .entry, .runningBlock: workspace?.name.shownName ?? ""
        }
    }

    /// Whether it comes from a calendar.
    var isMeeting: Bool {
        if case .meeting = kind {
            return true
        }
        return false
    }

    /// The issue of the block or the entry, or `nil` for none and for a meeting.
    private var issue: Issue? {
        switch kind {
        case .meeting: nil
        case let .runningBlock(block, _): block.issueLink?.issue
        case let .entry(entry): entry.entry.issueLink?.issue
        }
    }

    /// Where a meeting comes from, as the prototype says it: "Globex
    /// calendar" for a calendar of a workspace, otherwise "Meeting", and
    /// "Globex calendar, not counted" while its workspace is off, or
    /// "Meeting, not counted" with no workspace while every workspace is.
    /// "Counted for Acme" once a meeting slot counts it in Acme's plan.
    private var meetingSource: Text {
        if !isCounted {
            return workspace.map { Text("\($0.name.shownName) calendar, not counted") } ?? Text("Meeting, not counted")
        }
        if let countedFor = offer?.countedFor {
            return Text("Counted for \(countedFor.name.shownName)")
        }
        return workspace.map { Text("\($0.name.shownName) calendar") } ?? Text("Meeting")
    }

    /// Under the title in the panel's "Today": where a meeting comes from,
    /// or "ACM-412, running", or "paused" for a paused block with no issue.
    var panelDetail: Text {
        switch kind {
        case .meeting: meetingSource
        case let .runningBlock(_, status):
            switch status.state {
            case .paused: issue.map { Text("\($0.key), paused") } ?? Text("paused")
            case .onBreak: issue.map { Text("\($0.key), on a break") } ?? Text("on a break")
            default: issue.map { Text("\($0.key), running") } ?? Text("running")
            }
        case let .entry(entry): Text(entry.entry.kind.name)
        }
    }

    /// The running block's state as the compact panel says it, with the time
    /// its countdown shows: "running, 1:24 left", "paused, 1:24 left", or on
    /// a break the break's time, "on a break, 0:04 left". `nil` for the rest.
    var blockStatus: Text? {
        guard case let .runningBlock(_, status) = kind else { return nil }
        return Self.blockStatus(status)
    }

    private static func blockStatus(_ status: TimerStatus) -> Text {
        let left = MenuBarLabel.hoursAndMinutes(status.countdownLeft ?? 0)
        return switch status.state {
        case .paused: Text("paused, \(left) left")
        case .onBreak: Text("on a break, \(left) left")
        default: Text("running, \(left) left")
        }
    }

    /// Beside the title on the timeline: where a meeting comes from, or the
    /// issue's key and title, or nothing for a block or an entry with no issue.
    var timelineDetail: Text? {
        if isMeeting {
            return meetingSource
        }
        return issue.map { Text(verbatim: $0.title.isEmpty ? $0.key : "\($0.key) \($0.title)") }
    }

    /// Grey for a meeting, the workspace's color for the rest.
    var barColor: Color {
        if case .meeting = kind {
            return Color.muted
        }
        return workspace?.color.color ?? Color.muted
    }

    /// What VoiceOver reads: what it is, its start and end, and its title,
    /// and "counted for Acme" once a meeting slot counts it.
    var spokenLabel: Text {
        switch kind {
        case let .meeting(meeting):
            let from = timeOfDay(meeting.start), until = timeOfDay(meeting.end)
            if let countedFor = offer?.countedFor {
                return Text("Meeting from \(from) to \(until), \(title), counted for \(countedFor.name.shownName)")
            }
            if let workspace, !isCounted {
                return Text("Meeting from \(from) to \(until), \(title), \(workspace.name.shownName), not counted")
            }
            if let workspace {
                return Text("Meeting from \(from) to \(until), \(title), \(workspace.name.shownName)")
            }
            if !isCounted {
                return Text("Meeting from \(from) to \(until), \(title), not counted")
            }
            return Text("Meeting from \(from) to \(until), \(title)")
        case let .runningBlock(block, status):
            let from = timeOfDay(block.plannedStart), until = timeOfDay(status.plannedEnd ?? end)
            return Text("\(title) from \(from) to \(until), \(Self.blockStatus(status))")
        case let .entry(entry):
            let until = entry.isRunning ? String(localized: "now") : timeOfDay(end)
            return Text("\(title), \(Text(entry.entry.kind.name)) from \(timeOfDay(start)) to \(until)")
        }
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
