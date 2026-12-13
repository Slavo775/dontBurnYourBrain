import DontBurnCore
import os
import SwiftData
import SwiftUI

/// One day's time off as History marks it, so a short week does not look
/// like forgotten time.
struct DayTimeOff: Identifiable {
    /// The day's start.
    let day: Date
    /// One per workspace with time off, and one for every workspace.
    let notes: [Note]

    var id: Date {
        day
    }

    /// One workspace's time off on the day.
    struct Note: Identifiable {
        let note: TimeOffNote
        /// The workspace, or `nil` for every workspace.
        let workspace: Workspace?
        /// The day, from its midnight to the next.
        let day: DateInterval

        var id: UUID? {
            note.workspaceID
        }

        /// The hatching's colour: the workspace's, or grey for every workspace.
        var color: Color {
            workspace?.color.color ?? Color.muted
        }

        /// The chart's short mark: "Globex off", or "Day off" for every workspace.
        var mark: String {
            workspace.map { String(localized: "\($0.name.shownName) off") } ?? String(localized: "Day off")
        }

        /// "**Globex out of office** all day", with ", worked anyway" when he
        /// worked during it, or its hours, such as "until 13:00", when it did
        /// not cover the working hours. A day off of every workspace says
        /// "Every workspace".
        var sentence: AttributedString {
            let name = workspace?.name.shownName ?? String(localized: "Every workspace")
            let hours = note.times.map { offHoursText($0, in: day) }.formatted(.list(type: .and))
            return switch (note.isAllDay, note.isWorkedAnyway) {
            case (true, false): AttributedString(localized: "**\(name) out of office** all day")
            case (true, true): AttributedString(localized: "**\(name) out of office** all day, worked anyway")
            case (false, false): AttributedString(localized: "**\(name) out of office** \(hours)")
            case (false, true): AttributedString(localized: "**\(name) out of office** \(hours), worked anyway")
            }
        }

        /// ``sentence`` as plain words, for VoiceOver.
        var spoken: String {
            String(sentence.characters)
        }
    }
}

/// Reads the time off in `interval`, History's range or a past day of Today,
/// and hands `content` one ``DayTimeOff`` per day that has any, in day order,
/// and each day of `interval` with its meetings and Out of office entries as
/// read. With no `interval` it reads nothing and hands none.
///
/// The Out of office entries of the range are read from the calendars once
/// for it and never kept, see ``CalendarConnection/days(in:calendar:)``, and
/// again at each reading of the calendars, so a meeting marked "Not going"
/// shows at once. Today's follow the calendars as Today does. Without a
/// calendar, or while it cannot be read, only days off by hand show.
struct TimeOffReader<Content: View>: View {
    let context: ModelContext
    let interval: DateInterval?
    @ViewBuilder let content: ([DayTimeOff], [MeetingDay]) -> Content

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    /// Whose working hours say what is off all day, or `nil` for the standard ones.
    @Environment(Countdown.self) private var countdown: Countdown?
    /// Each day of `interval`, with the entries read once for it.
    @State private var days: [MeetingDay] = []

    /// What a new reading waits for: another interval, or another reading of the calendars.
    private struct Reading: Equatable {
        let interval: DateInterval?
        let readings: Int?
    }

    var body: some View {
        content(timeOff, days)
            .task(id: Reading(interval: interval, readings: calendars?.readings)) {
                await read()
            }
    }

    /// Reads the days of `interval` with their entries, or without any once
    /// the reason they could not be read is logged.
    private func read() async {
        guard let interval else {
            days = []
            return
        }
        let withoutCalendar = MeetingDay.days(
            in: interval, calendar: .current, events: [], choices: CalendarChoices([]),
        )
        do {
            let read = try await calendars?.days(in: interval, calendar: .current) ?? withoutCalendar
            // A newer reading took over while this one waited, and writes its own days.
            guard !Task.isCancelled else { return }
            days = read
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("Could not read the time off of History: \(error.localizedDescription)")
            days = withoutCalendar
        }
    }

    /// The days with time off, or none once the reason they could not be read is logged.
    private var timeOff: [DayTimeOff] {
        do {
            let workspaces = try Dictionary(
                context.fetch(FetchDescriptor<Workspace>()).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first },
            )
            return try days.compactMap { day -> DayTimeOff? in
                // Today's entries as the calendars hold them now.
                let read = calendars?.today.flatMap { $0.bounds == day.bounds ? $0 : nil } ?? day
                let hours = countdown?.workingHours.hours ?? .standard
                let notes = try TimeOffDay(read, in: context).notes(during: hours)
                    .compactMap { note -> DayTimeOff.Note? in
                        let workspace = note.workspaceID.flatMap { workspaces[$0] }
                        // The time off of a workspace that is gone shows no more.
                        guard note.workspaceID == nil || workspace != nil else { return nil }
                        return DayTimeOff.Note(note: note, workspace: workspace, day: day.bounds)
                    }
                return notes.isEmpty ? nil : DayTimeOff(day: day.bounds.start, notes: notes)
            }
        } catch {
            Self.log.error("Could not read the time off of History: \(error.localizedDescription)")
            return []
        }
    }

    private static var log: Logger {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "timeOff")
    }
}

/// A past day in Today: one hatched band per workspace with time off, as
/// today's, with no button. Nothing on a day without.
struct DayTimeOffBands: View {
    let notes: [DayTimeOff.Note]

    var body: some View {
        if !notes.isEmpty {
            VStack(spacing: 8) {
                ForEach(notes) { note in
                    TimeOffBand(color: note.color, text: note.sentence)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }
}

/// Under the chart of Week and Month: each day's time off in words, one
/// line per day and workspace, such as "Tue 8 Dec  **Globex out of office**
/// all day, worked anyway". The chart marks the same days.
struct TimeOffList: View {
    let days: [DayTimeOff]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Time off")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.muted)
                .accessibilityAddTraits(.isHeader)
            ForEach(days) { day in
                ForEach(day.notes) { note in
                    HStack(spacing: 10) {
                        Image(systemName: awaySymbol)
                            .foregroundStyle(note.color)
                            .accessibilityHidden(true)
                        Text(day.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .monospacedDigit()
                            .foregroundStyle(Color.muted)
                            .frame(minWidth: 84, alignment: .leading)
                        Text(strongInInk(note.sentence))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
