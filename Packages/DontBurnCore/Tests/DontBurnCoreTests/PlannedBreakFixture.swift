@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: planned breaks on the day plan of Monday 7 December 2026 in
// Prague, around ``mondayMeetings`` (Acme weekly 10–11, Globex sync
// 14–14:30), planned at 8:00 unless a test says otherwise.

extension Desk {
    /// Plans a break named `name` from `start` for `minutes` on `day`, at `now`.
    @discardableResult
    func addBreak(
        _ start: Date, _ minutes: Int, _ name: String = "Lunch",
        on day: MeetingDay = mondayMeetings, now: Date = morning,
    ) throws -> PlannedBreak {
        try planner.addBreak(at: start, minutes: minutes, name: name, on: day, now: now)
    }

    /// Stores a planned break past the plan's checks, as sync can leave one, and saves.
    @discardableResult
    func storedBreak(_ start: Date, _ minutes: Int, _ name: String = "Lunch") throws -> PlannedBreak {
        let plannedBreak = PlannedBreak(plannedStart: start, plannedMinutes: minutes, name: name)
        context.insert(plannedBreak)
        try context.save()
        return plannedBreak
    }

    /// Every planned break in the store, earliest first.
    func storedBreaks() throws -> [PlannedBreak] {
        try context.fetch(FetchDescriptor<PlannedBreak>(sortBy: [SortDescriptor(\.plannedStart)]))
    }
}

/// `plannedBreak` as `name start+minutes`, its start on Prague's clock, `-`
/// for no name and ` started` once started, such as `Lunch 12:00+60`.
func breakLine(_ plannedBreak: PlannedBreak) -> String {
    let clock = prague.dateComponents([.hour, .minute], from: plannedBreak.plannedStart)
    let start = String(format: "%ld:%02ld", clock.hour ?? 0, clock.minute ?? 0)
    let name = plannedBreak.name.isEmpty ? "-" : plannedBreak.name
    return "\(name) \(start)+\(plannedBreak.plannedMinutes)\(plannedBreak.isStarted ? " started" : "")"
}

/// Each of `breaks` as ``breakLine(_:)``.
func breakLines(_ breaks: [PlannedBreak]) -> [String] {
    breaks.map(breakLine)
}

/// `item` as ``blockLine(_:)`` or ``breakLine(_:)`` says it.
func itemLine(_ item: PlannedItem?) -> String? {
    switch item {
    case let .block(block): blockLine(block)
    case let .plannedBreak(plannedBreak): breakLine(plannedBreak)
    case nil: nil
    }
}

/// `plannedBreak` as another context on the same store finds it.
func foundBreak(_ plannedBreak: PlannedBreak, in context: ModelContext) throws -> PlannedBreak {
    let id = plannedBreak.id
    return try #require(try context.fetch(FetchDescriptor<PlannedBreak>(predicate: #Predicate { $0.id == id })).first)
}
