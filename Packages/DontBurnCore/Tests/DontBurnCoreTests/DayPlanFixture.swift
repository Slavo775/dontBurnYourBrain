@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: the day plan on Monday 7 December 2026 in Prague unless a test
// says otherwise, with the working day from 9:00 to 17:00 and the sample
// workspaces of ``Desk``. Every meeting title is invented.

/// The working day from 9:00 to 17:00, the same on every day.
let nineToFive = WorkingHours(start: 9 * 60, end: 17 * 60)

/// The working day from midnight to the next midnight.
let wholeDay = WorkingHours(start: 0, end: 24 * 60)

/// Monday, with Acme weekly from 10 to 11 and Globex sync from 14 to 14:30.
let mondayMeetings = meetingDay([
    calendarEvent("Acme weekly", monday(10), monday(11)),
    calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects),
])

/// Monday from 9:00 to 17:00, the working day of ``mondayMeetings``.
let mondayWorkingDay = nineToFive.interval(on: mondayMeetings, in: prague)

/// Monday at 8:00, before the working day: when blocks are planned unless a test says otherwise.
let morning = monday(8)

/// Tuesday 8 December 2026 at `hour`:`minute` on Prague's clock.
func tuesday(_ hour: Int, _ minute: Int = 0) -> Date {
    local(12, 8, hour, minute)
}

/// `value` minutes as seconds, the unit of the summary.
func mins(_ value: Double) -> TimeInterval {
    value * 60
}

extension Desk {
    /// A planner on the desk's store.
    var planner: DayPlanner {
        DayPlanner(context: context)
    }

    /// The plan of `day`, Monday unless said otherwise, read at `now`.
    func dayPlan(_ day: MeetingDay = mondayMeetings, at now: Date) throws -> DayPlan {
        try DayPlan(day, in: context, now: now)
    }

    /// Plans a block for `workspace` from `start` for `minutes` on `day`, at `now`.
    @discardableResult
    func add(
        _ workspace: Workspace, _ start: Date, _ minutes: Int,
        on day: MeetingDay = mondayMeetings, now: Date = morning,
    ) throws -> TimeBlock {
        try planner.add(workspace, at: start, minutes: minutes, on: day, now: now)
    }

    /// Stores a planned block past the plan's checks, as sync or a meeting
    /// moved later can leave one, and saves.
    @discardableResult
    func stored(_ workspace: Workspace, _ start: Date, _ minutes: Int) throws -> TimeBlock {
        let block = TimeBlock(workspace: workspace, plannedStart: start, plannedMinutes: minutes)
        context.insert(block)
        try context.save()
        return block
    }

    /// The seeded preset named `name`. Seed the presets first.
    func seededPreset(_ name: String) throws -> FocusPreset {
        try #require(try context.fetch(FetchDescriptor<FocusPreset>()).first { $0.name == name })
    }
}

/// `block` as `workspace start+minutes`, its start on Prague's clock, such as `Acme 9:15+45`.
func blockLine(_ block: TimeBlock) -> String {
    let clock = prague.dateComponents([.hour, .minute], from: block.plannedStart)
    let start = String(format: "%ld:%02ld", clock.hour ?? 0, clock.minute ?? 0)
    return "\(block.workspace?.name ?? "-") \(start)+\(block.plannedMinutes)"
}

/// Each of `blocks` as ``blockLine(_:)``.
func blockLines(_ blocks: [TimeBlock]) -> [String] {
    blocks.map(blockLine)
}
