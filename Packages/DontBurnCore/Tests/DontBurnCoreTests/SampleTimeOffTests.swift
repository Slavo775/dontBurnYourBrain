@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #131: the sample Out of office of `-DontBurnSampleTimeOff`, on Tuesday
// 8 December 2026 at 10:30 in Prague and the Monday before, with the sample
// calendars counted in their own workspaces. Without the argument the sample
// day is as it was.

/// Tuesday at 10:30, the sample's moment.
private let tuesdayMorning = local(12, 8, 10, 30)

/// The sample set in memory at ``tuesdayMorning``, with its workspaces in order.
private func sampleStore() throws -> (context: ModelContext, workspaces: [Workspace]) {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: tuesdayMorning)
    let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
    return (context, workspaces)
}

/// The sample calendars counted in Acme and Globex, as the sample's choices do.
private func sampleChoices(_ workspaces: [Workspace]) -> CalendarChoices {
    counting((SampleData.calendars[0].id, workspaces[0].id), (SampleData.calendars[1].id, workspaces[1].id))
}

/// The day that holds `date`, with the sample meetings and `extra`.
private func sampleDay(_ date: Date, _ extra: [CalendarEvent], _ workspaces: [Workspace]) -> MeetingDay {
    MeetingDay(
        date, in: prague, events: SampleData.meetings(on: date, in: prague) + extra,
        choices: sampleChoices(workspaces),
    )
}

@Test func `the sample Out of office comes only from its argument's three values`() {
    #expect(SampleTimeOff(launchArgument: "globex") == .globex)
    #expect(SampleTimeOff(launchArgument: "every") == .every)
    #expect(SampleTimeOff(launchArgument: "half-day") == .halfDay)
    let long = String(repeating: "g", count: 17)
    for raw in [nil, "", "Globex", "EVERY", "halfDay", "half day", "globex ", "none", long] {
        #expect(SampleTimeOff(launchArgument: raw) == nil, "\(raw ?? "nil")")
    }
}

@Test(arguments: [SampleTimeOff.globex, .every, .halfDay])
func `each sample Out of office lies today and the day before, unavailable, and is never a meeting`(
    timeOff: SampleTimeOff,
) throws {
    let (_, workspaces) = try sampleStore()
    let entries = SampleData.outOfOffice(timeOff, on: tuesdayMorning, in: prague)

    #expect(entries.count == (timeOff == .every ? 4 : 2))
    #expect(entries.allSatisfy { $0.title == "Out of office" && $0.availability == .unavailable })
    #expect(Set(entries.map(\.id)).count == entries.count)
    for date in [tuesdayMorning, local(12, 7, 12)] {
        let day = sampleDay(date, entries, workspaces)
        #expect(day.outOfOffice.count == (timeOff == .every ? 2 : 1))
        #expect(!day.meetings.contains { $0.title == "Out of office" })
        let hours = day.outOfOffice.map { "\(onClock($0.start))–\(onClock($0.end))" }
        let date = prague.component(.day, from: date)
        if timeOff == .halfDay {
            #expect(hours == ["\(date) 9:00–\(date) 13:00"])
        } else {
            #expect(hours.allSatisfy { $0 == "\(date) 0:00–\(date + 1) 0:00" })
        }
    }
}

@Test(arguments: [SampleTimeOff.globex, .every, .halfDay])
func `the sample marks yesterday's Globex time off worked anyway, and every takes Personal's day off by hand`(
    timeOff: SampleTimeOff,
) throws {
    let (context, workspaces) = try sampleStore()
    try SampleData.seedTimeOff(timeOff, into: context, now: tuesdayMorning, calendar: prague)
    let entries = SampleData.outOfOffice(timeOff, on: tuesdayMorning, in: prague)

    let yesterday = try TimeOffDay(sampleDay(local(12, 7, 12), entries, workspaces), in: context)
    let worked = Dictionary(uniqueKeysWithValues: yesterday.notes().map { ($0.workspaceID, $0.isWorkedAnyway) })
    #expect(worked[workspaces[1].id] == true)
    #expect(worked[workspaces[0].id] == (timeOff == .every ? false : nil))

    let today = try DayOff(sampleDay(tuesdayMorning, entries, workspaces), in: context, now: tuesdayMorning,
                           calendar: prague)
    #expect(today.timeOff?.marks.contains(where: \.isWorkedAnyway) == false)
    #expect(today.hasDayOffByHand(for: workspaces[2].id) == (timeOff == .every))
    #expect(today.isQuiet == (timeOff == .every))
    #expect(today.off(workspaces[1].id) == (timeOff == .halfDay ? .until(local(12, 8, 13)) : .allDay))
    #expect(try context.fetchCount(FetchDescriptor<TimeOff>()) == (timeOff == .every ? 2 : 1))
}

@Test func `without the argument the sample day has no time off, and nothing in it changes`() throws {
    let (context, workspaces) = try sampleStore()
    let day = sampleDay(tuesdayMorning, [], workspaces)
    let today = try DayOff(day, in: context, now: tuesdayMorning, calendar: prague)

    #expect(day.outOfOffice.isEmpty)
    #expect(today.timeOff?.marks == [])
    #expect(!today.isQuiet)
    #expect(today.meetings?.meetings == day.meetings)
    #expect(today.bands(of: workspaces).isEmpty)
    #expect(try context.fetchCount(FetchDescriptor<TimeOff>()) == 0)
}
