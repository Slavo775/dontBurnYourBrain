import DontBurnCore
import SwiftData
import SwiftUI

#if DEBUG
/// The sample day as Today reads it, with every sample calendar counted, for the previews.
@MainActor
struct SampleDay {
    /// The sample data's now.
    static let now = Date(timeIntervalSince1970: 1_768_466_490)

    let context: ModelContext
    let log: DayLog
    let planning: PlanningDay
    let timeline: DayTimeline

    /// `nil` when the sample cannot be read, and the preview then shows nothing.
    init?() {
        guard let context = ModelContainer.sample?.mainContext else { return nil }
        let counted = CalendarChoices(SampleData.calendars.map {
            CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
        })
        let meetings = MeetingDay(
            Self.now, in: .current, events: SampleData.meetings(on: Self.now, in: .current), choices: counted,
        )
        guard let log = try? DayLog(day: Self.now, in: context, now: Self.now, calendar: .current),
              let planning = try? PlanningDay(meetings, workingHours: .standard, in: context, now: Self.now),
              let timeline = try? DayTimeline(
                  day: Self.now, entries: log.items, meetings: meetings, choices: counted, in: context, now: Self.now,
                  calendar: .current, workingHours: .standard,
              )
        else { return nil }
        self.context = context
        self.log = log
        self.planning = planning
        self.timeline = timeline
    }
}
#endif
