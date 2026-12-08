import DontBurnCore
import os
import SwiftData
import SwiftUI

/// History's marks of the time off in `interval`, in Day, Week and Month, so
/// a short week does not look like forgotten time: one line per day and
/// workspace with time off, such as "Mon 7 Dec: Globex out of office all
/// day, worked anyway". Nothing while there is none.
///
/// The Out of office entries of the range are read from the calendars once
/// for it and never kept, see ``CalendarConnection/days(in:calendar:)``, and
/// today's follow the calendars as Today does. Without a calendar, or while
/// it cannot be read, only days off by hand show.
struct TimeOffMarks: View {
    let context: ModelContext
    let interval: DateInterval

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    /// Each day of `interval`, with the entries read once for it.
    @State private var days: [MeetingDay] = []

    var body: some View {
        let lines = lines
        VStack(alignment: .leading, spacing: 4) {
            // By place, since two workspaces may share a name.
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Label(line, systemImage: "rectangle.portrait.and.arrow.right")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, lines.isEmpty ? 0 : 8)
        .task(id: interval) {
            await read()
        }
    }

    /// Reads the days of `interval` with their entries, or without any once
    /// the reason they could not be read is logged.
    private func read() async {
        let withoutCalendar = MeetingDay.days(
            in: interval, calendar: .current, events: [], choices: CalendarChoices([]),
        )
        do {
            days = try await calendars?.days(in: interval, calendar: .current) ?? withoutCalendar
        } catch {
            Self.log.error("Could not read the time off of History: \(error.localizedDescription)")
            days = withoutCalendar
        }
    }

    /// One line per day and workspace with time off, in day order, or none
    /// once the reason they could not be read is logged.
    private var lines: [String] {
        do {
            let workspaces = try Dictionary(
                context.fetch(FetchDescriptor<Workspace>()).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first },
            )
            return try days.flatMap { day -> [String] in
                // Today's entries as the calendars hold them now.
                let read = calendars?.today.flatMap { $0.bounds == day.bounds ? $0 : nil } ?? day
                return try TimeOffDay(read, in: context).notes().compactMap { note -> String? in
                    let workspace = note.workspaceID.flatMap { workspaces[$0] }
                    // The time off of a workspace that is gone shows no more.
                    guard note.workspaceID == nil || workspace != nil else { return nil }
                    return Self.line(note, workspace: workspace, on: day.bounds.start)
                }
            }
        } catch {
            Self.log.error("Could not read the time off of History: \(error.localizedDescription)")
            return []
        }
    }

    /// "Mon 7 Dec: Globex out of office all day", with ", worked anyway"
    /// when he worked during it, or "part of the day" when it did not cover
    /// the working hours. A day off of every workspace says "Every workspace".
    private static func line(_ note: TimeOffNote, workspace: Workspace?, on day: Date) -> String {
        let date = day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let name = workspace?.name.shownName ?? String(localized: "Every workspace")
        return switch (note.isAllDay, note.isWorkedAnyway) {
        case (true, false): String(localized: "\(date): \(name) out of office all day")
        case (true, true): String(localized: "\(date): \(name) out of office all day, worked anyway")
        case (false, false): String(localized: "\(date): \(name) out of office part of the day")
        case (false, true): String(localized: "\(date): \(name) out of office part of the day, worked anyway")
        }
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "timeOff")
}
