@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #133: the sample's planned blocks, which the Dev build shows on
// Today's timeline, keep clear of the running block of every timer scenario
// and of the sample meetings, so the plan allows them where they are. Read
// in Prague on Tuesday 8 December 2026.

/// The sample meetings of `now`'s day, both sample calendars counted.
private func sampleMeetings(on now: Date) -> MeetingDay {
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    return MeetingDay(now, in: prague, events: SampleData.meetings(on: now, in: prague), choices: counted)
}

@Test func `without a calendar the sample blocks start two hours on, at a quarter hour, half an hour apart`() {
    #expect(SampleData.plannedStarts(after: tuesday(9, 5), minutes: [60, 45], calendar: nil) == [
        tuesday(11, 15), tuesday(12, 45),
    ])
}

@Test func `with a calendar each sample block moves past the sample meetings and the lunch break in its way`() {
    // 11:15 would meet Acme design review until 11:30, 11:30 the lunch break
    // from 12:00 to 13:00, and 13:00 Globex all hands until 14:00. Half an
    // hour after 15:00, 15:30 would meet Acme focus time until 16:00.
    #expect(SampleData.plannedStarts(after: tuesday(9, 5), minutes: [60, 45], calendar: prague) == [
        tuesday(14), tuesday(16),
    ])
}

@Test(arguments: TimerScenario.allCases)
func `with every timer scenario the sample's planned blocks have nothing in their way`(scenario: TimerScenario) throws {
    let times = [tuesday(9, 5)] + (6 ... 19).map { tuesday($0) }
    for now in times {
        let context = try ModelContext(ModelStore.inMemory())
        try SampleData.seed(into: context, now: now, calendar: prague)
        try scenario.apply(to: context, now: now)
        let planned = try blocks(context).filter { $0.state == .planned }
        let timed = SampleData.meetings(on: now, in: prague).filter { !$0.isAllDay }

        #expect(planned.count == 2, "\(onClock(now))")
        for block in planned {
            let day = sampleMeetings(on: block.plannedStart)
            #expect(try DayPlan(day, in: context, now: now).obstacle(for: block) == nil, "\(onClock(now))")
            let end = block.plannedStart.addingTimeInterval(TimeInterval(block.plannedMinutes * 60))
            #expect(!timed.contains { $0.start < end && $0.end > block.plannedStart }, "\(onClock(now))")
        }
    }
}
