import DontBurnCore
import os
import SwiftData
import SwiftUI

// The panels' meeting parts. Each reads today's meetings from the calendars
// in the environment, and is left out while there are none to read: no
// calendar counts, the permission is not allowed, or there is no local
// store. Meeting titles are shown, never logged.

/// Under "Nothing running": "Free until 11:30", or "Free for the rest of the
/// day". Left out while a meeting is under way.
struct FreeTimeLine: View {
    /// The moment it is read at.
    let now: Date

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        Group {
            switch calendars?.today?.freeTime(at: now) {
            case let .until(end)?: Text("Free until \(timeOfDay(end))")
            case .restOfDay?: Text("Free for the rest of the day")
            case nil: EmptyView()
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.muted)
        .lineLimit(1)
    }
}

/// The compact panel's footer: today's tracked time, or while a block runs
/// the next meeting in its place, as the prototype draws it: "Next: Sprint
/// sync at 11:30". One line, cut in the middle, so the time stays and the
/// panel never widens.
struct PanelFooter: View {
    let tracked: String
    let countdown: Countdown

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        Group {
            if countdown.state.hasBlock, let next = calendars?.today?.nextMeeting(after: countdown.now) {
                Text("Next: \(next.title.shownName) at \(timeOfDay(next.start))")
                    .truncationMode(.middle)
            } else {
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

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        if let meeting = calendars?.today?.meeting(startingInBlockFrom: now, minutes: minutes) {
            Text("A meeting starts at \(timeOfDay(meeting.start))")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The expanded panel's "Today", under the four actions: the running block
/// and the meetings still ahead, each with its start and its length.
struct PanelTodayList: View {
    let countdown: Countdown

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    // ponytail: a fixed cut, with no "more" row. The window shows the whole day.
    /// The most rows shown, so the timer's column keeps its height.
    private static let rowLimit = 5

    var body: some View {
        if let calendars, let today = calendars.today, let context = countdown.context {
            VStack(alignment: .leading, spacing: 8) {
                Text("Today")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.muted)
                    .accessibilityAddTraits(.isHeader)
                let items = ahead(today: today, choices: calendars.choices, in: context)
                if items.isEmpty {
                    Text("No more meetings today")
                        .foregroundStyle(Color.muted)
                }
                ForEach(items.prefix(Self.rowLimit)) { item in
                    PanelTodayRow(item: item)
                }
            }
        }
    }

    /// What is still ahead at the countdown's moment, or nothing once the
    /// reason it could not be read is logged.
    private func ahead(today: MeetingDay, choices: CalendarChoices, in context: ModelContext) -> [DayTimeline.Item] {
        do {
            return try DayTimeline(
                day: countdown.now, entries: [], meetings: today, choices: choices, in: context, now: countdown.now,
                calendar: .current,
            ).ahead(of: countdown.now)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                .error("Could not read today's timeline: \(error.localizedDescription)")
            return []
        }
    }
}

/// One row of the panel's "Today": the start, a bar in the workspace's color
/// or grey for a meeting, the title and what it is, and the length.
private struct PanelTodayRow: View {
    let item: DayTimeline.Item

    var body: some View {
        HStack(spacing: 10) {
            Text(timeOfDay(item.start))
                .monospacedDigit()
                .foregroundStyle(Color.muted)
            RoundedRectangle(cornerRadius: 2)
                .fill(item.barColor)
                .frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: item.title)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                item.detail
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .monospacedDigit()
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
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

    /// What it is, under the title: the meeting's workspace, "running", or
    /// the entry's kind.
    var detail: Text {
        switch kind {
        case .meeting: workspace.map { Text(verbatim: $0.name.shownName) } ?? Text("Meeting")
        case .runningBlock: Text("Running")
        case let .entry(entry): Text(entry.entry.kind.name)
        }
    }

    /// Grey for a meeting, the workspace's color for the rest.
    var barColor: Color {
        if case .meeting = kind {
            return Color.muted
        }
        return workspace?.color.color ?? Color.muted
    }

    /// The meeting's whole length, or the length on the day.
    var length: TimeInterval {
        if case let .meeting(meeting) = kind {
            return meeting.end.timeIntervalSince(meeting.start)
        }
        return end.timeIntervalSince(start)
    }

    /// What VoiceOver reads: what it is, its start and end, and its title.
    var spokenLabel: Text {
        switch kind {
        case let .meeting(meeting):
            let from = timeOfDay(meeting.start), until = timeOfDay(meeting.end)
            if let workspace {
                return Text("Meeting from \(from) to \(until), \(title), \(workspace.name.shownName)")
            }
            return Text("Meeting from \(from) to \(until), \(title)")
        case .runningBlock:
            return Text("\(title), running from \(timeOfDay(start)) to \(timeOfDay(end))")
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
        PanelTodayList(countdown: countdown)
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
