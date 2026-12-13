@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #176: what Today's keys do with a chosen meeting, on Monday 7
// December 2026 in Prague at noon, with the working day from 9:00 to 17:00.
// Return adds or counts it, Delete asks to remove it once there is
// something to take back, or else marks it "Not going", and the keys that
// move or stretch, and I, do nothing.

private let noon = monday(12)
private let weekly = calendarEvent("Acme weekly", monday(9), monday(10))
private let standup = calendarEvent("Acme standup", monday(11, 30), monday(12, 30))
private let review = calendarEvent("Acme review", monday(14), monday(15))
private let planning = calendarEvent("Globex planning", monday(15), monday(16), in: globexProjects)

@MainActor
private struct MeetingKeys {
    let desk: Desk
    let choice = PlanChoice()
    /// The calendars the day is read with: the desk's, or Globex's in none.
    let choices: CalendarChoices

    init(globexHasWorkspace: Bool = true) throws {
        desk = try Desk()
        choices = counting((acmeTeam, desk.acme.id), (globexProjects, globexHasWorkspace ? desk.globex.id : nil))
    }

    /// The day as Today reads it again after each change.
    func day() throws -> PlanningDay {
        try PlanningDay(
            desk.day([weekly, standup, review, planning], choices: choices), workingHours: nineToFive,
            in: desk.context, now: noon,
        )
    }

    /// What `intent` does with `meeting` chosen, as `step title workspace [choices]`,
    /// `mark title` for a "Not going" mark, or `ignored`.
    func press(_ intent: PlanChoice.Intent, on meeting: CalendarEvent) throws -> String {
        choice.choose(meeting)
        return try line(of: choice.press(intent, on: day(), planner: desk.planner, now: noon))
    }

    private func line(of outcome: PlanChoice.Outcome) -> String {
        switch outcome {
        case let .meeting(step, offer):
            "\(step) \(offer.meeting.title) \(offer.workspace?.name ?? "-") "
                + "[\(offer.choices.map(\.name).joined(separator: " "))]"
        case let .attendance(mark, meeting):
            "\(mark) \(meeting.title)"
        case .ignored:
            "ignored"
        default:
            "something else"
        }
    }
}

@MainActor
@Test func `the Return key adds a meeting not tracked and counts one not started, each staying chosen`() throws {
    let keys = try MeetingKeys()

    #expect(try keys.press(.open, on: weekly) == "add Acme weekly Acme [Acme Globex Personal]")
    #expect(keys.choice.item == .meeting(weekly.key))
    #expect(try keys.press(.open, on: review) == "count Acme review Acme [Acme]")
    #expect(keys.choice.item == .meeting(review.key))
    #expect(try keys.press(.open, on: planning) == "count Globex planning Globex [Globex]")
}

@MainActor
@Test func `the Return key on a meeting of a calendar with no workspace leaves the choice to the dialog`() throws {
    let keys = try MeetingKeys(globexHasWorkspace: false)
    let earlier = calendarEvent("Globex sync", monday(8), monday(9), in: globexProjects)
    let day = try PlanningDay(
        keys.desk.day([earlier, planning], choices: keys.choices), workingHours: nineToFive, in: keys.desk.context,
        now: noon,
    )

    keys.choice.choose(planning)
    guard case let .meeting(step, offer) = try keys.choice.press(.open, on: day, planner: keys.desk.planner, now: noon)
    else {
        Issue.record("Return on a meeting to count opens nothing")
        return
    }
    #expect(step == .count)
    #expect(offer.workspace == nil)
    #expect(offer.choices.map(\.name) == ["Acme", "Globex", "Personal"])
    keys.choice.choose(earlier)
    guard case let .meeting(added, past) = try keys.choice.press(.open, on: day, planner: keys.desk.planner, now: noon)
    else {
        Issue.record("Return on a meeting to add opens nothing")
        return
    }
    #expect(added == .add)
    #expect(past.workspace == nil)
}

@MainActor
@Test func `the Delete key asks to remove a tracked meeting, or marks it not going; Return then is ignored`() throws {
    let keys = try MeetingKeys()

    #expect(try keys.press(.remove, on: weekly) == "notGoing Acme weekly")
    #expect(try keys.press(.remove, on: review) == "notGoing Acme review")

    try keys.desk.engine.take(weekly, in: keys.desk.acme.id, at: noon)
    try keys.desk.engine.count(review, for: keys.desk.acme.id, at: noon)

    #expect(try keys.press(.remove, on: weekly) == "remove Acme weekly - []")
    #expect(try keys.press(.remove, on: review) == "remove Acme review - []")
    #expect(keys.choice.item == .meeting(review.key))
    #expect(try keys.press(.open, on: weekly) == "ignored")
    #expect(try keys.press(.open, on: review) == "ignored")
}

@MainActor
@Test func `the keys that move or stretch do nothing to a meeting, and Escape chooses nothing`() throws {
    let keys = try MeetingKeys()
    try keys.desk.add(keys.desk.acme, monday(12, 30), 60, on: keys.day().plan.day, now: noon)
    let plan = try blockLines(keys.day().plan.blocks)

    for intent in [PlanChoice.Intent.moveEarlier, .moveLater, .shorter, .longer] {
        #expect(try keys.press(intent, on: review) == "ignored")
        #expect(keys.choice.item == .meeting(review.key))
    }
    #expect(try blockLines(keys.day().plan.blocks) == plan)
    #expect(try keys.desk.context.fetchCount(FetchDescriptor<TimeBlock>()) == 1)
    #expect(try keys.press(.dismiss, on: review) == "something else")
    #expect(keys.choice.item == nil)
}

@MainActor
@Test func `the key I on a chosen meeting opens no insert, whatever it offers, and the meeting stays chosen`() throws {
    let keys = try MeetingKeys()
    try keys.desk.engine.count(planning, for: keys.desk.globex.id, at: noon)
    let day = try keys.day()
    let steps = [weekly, review, planning].map { PlanChoice.meeting(.meeting($0.key), in: day)?.step }
    #expect(steps == [.add, .count, .remove])

    for meeting in [weekly, review, planning] {
        #expect(try keys.press(.insert, on: meeting) == "ignored", "\(meeting.title)")
        #expect(keys.choice.item == .meeting(meeting.key))
    }
    #expect(try blocks(keys.desk.context).isEmpty)
    #expect(try keys.desk.storedBreaks().isEmpty)
}

@MainActor
@Test func `the arrows stop at a meeting under way for its Not going, and an added one stays among the items`() throws {
    let keys = try MeetingKeys()
    // The keys of the meetings among the items, in the arrows' order.
    func meetings() throws -> [String] {
        try PlanChoice.items(of: keys.day()).compactMap { item in
            if case let .meeting(key) = item {
                key
            } else {
                nil
            }
        }
    }

    #expect(try meetings() == [weekly.key, standup.key, review.key, planning.key])
    try keys.desk.engine.take(weekly, in: keys.desk.acme.id, at: noon)
    #expect(try meetings() == [weekly.key, standup.key, review.key, planning.key])
    let underWay = try #require(PlanChoice.meeting(.meeting(standup.key), in: keys.day()))
    #expect(underWay.step == nil)
    #expect(underWay.attendances == [.notGoing])
}
