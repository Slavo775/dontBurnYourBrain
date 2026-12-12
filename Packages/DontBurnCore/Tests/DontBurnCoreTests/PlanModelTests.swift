@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #173: everything on the day plan is one TimeBlock with a kind and a
// note. A kind this version does not know is skipped everywhere, a planned
// break never runs, and each work entry a block opens starts with the block's
// note as it is then. Monday 7 December 2026 in Prague around
// ``mondayMeetings`` for the plan, and minutes after nine for the timer.

extension Desk {
    /// Stores a record of the kind `raw`, which this version does not know, as
    /// a newer version could sync it: for `workspace`, from `start` for
    /// `minutes`, in `state`.
    @discardableResult
    func unknownKind(
        _ workspace: Workspace?, _ start: Date, _ minutes: Int, state: TimeBlockState = .planned, raw: String = "slot",
    ) throws -> TimeBlock {
        let record = TimeBlock(workspace: workspace, plannedStart: start, plannedMinutes: minutes, state: state)
        record.kindRaw = raw
        context.insert(record)
        try context.save()
        return record
    }
}

/// The plan's numbers on Monday at `now` as one line each: the summary, the
/// offered items, the notifications, the next change and History's plan.
private func planNumbers(_ desk: Desk, at now: Date) throws -> [String] {
    let summary = try desk.mondayPlanning(at: now).summary()
    let due = try DuePlan(dayOff(desk, at: now), in: desk.context, calendar: prague)
    let nextMorning = tuesday(9)
    let past = try PastPlan(
        desk.day(), log: DayLog(day: monday(0), in: desk.context, now: nextMorning, calendar: prague),
        workingHours: nineToFive, in: desk.context, now: nextMorning,
    )
    return [
        "summary \(summary.planned) \(summary.meetings) \(summary.unplanned) \(summary.breaks) \(summary.outsideHours)",
        "columns \(summary.workspaces.map { "\($0.workspace.name) \($0.planned)/\($0.done)" })",
        "offered \(itemLine(due.offeredItem) ?? "-") \(due.offered.map(blockLine) ?? "-")",
        "ahead \(blockLines(due.ahead)) \(breakLines(due.breaksAhead))",
        "announced \(due.announcements.map(\.block))",
        "next \(due.nextChange(after: now).map { "\($0)" } ?? "-")",
        "history \(past.blocks.map(\.id)) \(past.comparison.workspaces.map(\.planned))",
    ]
}

// MARK: - A kind this version does not know

@Test func `a kind this version does not know is in neither list, never due, offered, announced or counted`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(15), 60)
    try desk.addBreak(monday(16, 30), 15)
    let before = try planNumbers(desk, at: monday(12, 5))

    let slot = try desk.unknownKind(desk.personal, monday(12), 60)
    let unnamed = try desk.unknownKind(nil, monday(13), 30)
    let started = try desk.unknownKind(desk.globex, monday(9), 30, state: .done)
    started.keptPlannedStart = monday(9)
    started.keptPlannedMinutes = 30
    try desk.context.save()

    #expect(slot.kind == nil)
    #expect(try planNumbers(desk, at: monday(12, 5)) == before)
    let plan = try desk.dayPlan(at: monday(12, 5))
    #expect(blockLines(plan.blocks) == ["Acme 15:00+60"])
    #expect(breakLines(plan.breaks) == ["Lunch 16:30+15"])
    #expect(plan.due == nil)
    #expect(!plan.missed.contains { $0.id == slot.id })
    let due = try DuePlan(dayOff(desk, at: monday(12, 5)), in: desk.context, calendar: prague)
    for record in [slot, unnamed, started] {
        #expect(!due.announcements.contains { $0.block == record.id })
        if case .notDue = due.start(fromAlertOf: record.id) {} else {
            Testing.Issue.record("a notification takes a kind this version does not know")
        }
    }
    #expect(try blocks(desk.context).count == 1)
    #expect(try plannedBreaks(desk.context).count == 1)
}

@Test func `with only a kind this version does not know the plan is empty, and nothing is planned`() throws {
    let desk = try Desk()
    let empty = try planNumbers(desk, at: monday(12, 5))

    try desk.unknownKind(desk.acme, monday(12), 60)

    #expect(try desk.dayPlan(at: monday(12, 5)).isEmpty)
    #expect(try planNumbers(desk, at: monday(12, 5)) == empty)
}

@Test func `a kind this version does not know is never started, from the plan or as a break`() throws {
    let desk = try Desk()
    let slot = try desk.unknownKind(desk.acme, monday(12), 60)

    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: slot, at: monday(12)) }
    #expect(throws: DayPlanError.breakNotPlanned) { try desk.engine.start(plannedBreak: slot, at: monday(12)) }
    #expect(slot.state == .planned)
    #expect(try entries(desk.context).isEmpty)
    #expect(try desk.engine.runningBlock() == nil)
}

@Test func `a kind this version does not know never runs, and the timer starts beside it as if it were not`() throws {
    let desk = try Desk()
    let slot = try desk.unknownKind(desk.acme, monday(9), 120, state: .running)

    #expect(try desk.engine.runningBlock() == nil)
    #expect(try desk.engine.settle(at: monday(9, 30)).state == .idle)
    try desk.engine.start(desk.globex, minutes: 30, at: monday(9, 30))

    #expect(try desk.engine.runningBlock()?.workspace === desk.globex)
    #expect(try desk.engine.settle(at: monday(9, 40)).state == .working)
    #expect(slot.stateRaw == TimeBlockState.running.rawValue)
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a kind this version does not know does not keep the whole day from being off`() throws {
    let desk = try Desk()
    let acmeCalendar = counting((acmeTeam, desk.acme.id))
    let day = try desk.offDay([acmeAllDay], choices: acmeCalendar)

    try desk.unknownKind(desk.globex, monday(14), 45)
    #expect(try day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))

    // A planned Globex block there does, as card #130 says.
    try desk.stored(desk.globex, monday(14), 45)
    #expect(try !day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
}

// MARK: - A planned break never runs

@Test func `a planned break started makes no entry and no running block, is done, and keeps its note`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)

    let started = try desk.engine.start(plannedBreak: lunch, at: monday(12))

    #expect(started.end == monday(13))
    #expect(lunch.state == .done)
    #expect(lunch.note == "Lunch")
    #expect(try desk.engine.runningBlock() == nil)
    #expect(try desk.engine.settle(at: monday(12, 30)).state == .idle)
    #expect(try entries(desk.context).isEmpty)
    #expect(throws: DayPlanError.breakNotPlanned) { try desk.engine.start(plannedBreak: lunch, at: monday(12, 1)) }
    let again = try foundBreak(lunch, in: desk.restarted().context)
    #expect(again.state == .done)
    #expect(again.note == "Lunch")
}

@Test func `a planned break is never started as a block`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.engine.start(desk.acme, minutes: 60, at: monday(11, 30))

    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: lunch, at: monday(12)) }
    #expect(lunch.state == .planned)
    #expect(try desk.engine.runningBlock()?.workspace === desk.acme)
    #expect(try entries(desk.context).map(\.end) == [nil])
}

@Test func `a break stored as running, as another device could leave it, is never running or offered`() throws {
    let desk = try Desk()
    let lunch = try desk.storedBreak(monday(12), 60)
    lunch.state = .running
    try desk.context.save()

    #expect(try desk.engine.runningBlock() == nil)
    #expect(try desk.engine.settle(at: monday(12, 5)).state == .idle)
    let due = try DuePlan(dayOff(desk, at: monday(12, 5)), in: desk.context, calendar: prague)
    #expect(due.offeredItem == nil)
    #expect(due.announcements.isEmpty)
    #expect(breakLines(due.plan.breaks) == ["Lunch 12:00+60 started"])
    try desk.engine.start(desk.acme, minutes: 30, at: monday(12, 5))
    #expect(try desk.engine.runningBlock()?.workspace === desk.acme)
    try expectHistoryKeepsRules(desk.context)
}

// MARK: - The schema

@Test func `a new block is of kind work with an empty note, and the schema keeps both with a default`() throws {
    let block = TimeBlock(workspace: nil, plannedStart: monday(9), plannedMinutes: 60)
    #expect(block.kindRaw == "work")
    #expect(block.kind == .work)
    #expect(block.note.isEmpty)
    #expect(TimeBlock(.break, plannedStart: monday(12), plannedMinutes: 60, note: "Lunch").kindRaw == "break")

    let entity = try #require(ModelStore.schema.entities.first { $0.name == "TimeBlock" })
    let kind = try #require(entity.attributes.first { $0.name == "kindRaw" })
    let note = try #require(entity.attributes.first { $0.name == "note" })
    #expect(kind.defaultValue as? String == "work")
    #expect(note.defaultValue as? String == "")
    #expect(!kind.isUnique)
    #expect(!note.isUnique)
    #expect(entity.uniquenessConstraints.isEmpty)
    #expect(!ModelStore.schema.entities.contains { $0.name == "PlannedBreak" })
}

// MARK: - The note a block gives its work entries

/// The entries, earliest first, as `kind 'note'`.
private func noteLines(_ context: ModelContext) throws -> [String] {
    try entries(context).map { "\($0.kind) '\($0.note)'" }
}

/// The running block, given the note `note` now, as card #177's form will.
private func noteRunning(_ engine: TimerEngine, _ note: String) throws {
    let block = try #require(try engine.runningBlock())
    block.note = note
}

/// A desk whose Acme block, planned at nine for `minutes` with the note
/// `Checkout`, was started from the plan at nine.
private func checkoutStarted(minutes: Int = 120) throws -> Desk {
    let desk = try Desk()
    let block = try desk.stored(desk.acme, nine, minutes)
    block.note = "Checkout"
    try desk.context.save()
    try desk.engine.start(planned: block, at: nine)
    return desk
}

@Test func `a block started from the plan opens its entry with its note, and a switch the next with its own`() throws {
    let desk = try checkoutStarted()
    let globex = try desk.stored(desk.globex, at(30), 30)
    globex.note = "Sync notes"
    try desk.context.save()

    try desk.engine.start(planned: globex, at: at(20))

    #expect(try noteLines(desk.context) == ["work 'Checkout'", "work 'Sync notes'"])
    #expect(try entries(desk.context).map { $0.block?.note } == ["Checkout", "Sync notes"])
}

@Test func `a resume after a pause and after a break opens the work with the block's note as it is then`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, rhythm: .none, at: nine)
    try noteRunning(desk.engine, "Checkout")

    try desk.engine.pause(at: at(10))
    try desk.engine.resume(at: at(15))
    try noteRunning(desk.engine, "Review")
    try desk.engine.startBreak(minutes: 5, at: at(30))
    try desk.engine.endBreak(at: at(33))

    #expect(try noteLines(desk.context) == ["work ''", "work 'Checkout'", "break ''", "work 'Review'"])
}

@Test func `the rhythm's breaks have no note, and the work after each starts with the block's`() throws {
    // 25/5 goes back to work by itself at the break's end, the waiting one on Resume.
    let desk = try runningOn25()
    try noteRunning(desk.engine, "Checkout")
    try desk.engine.startBreak(minutes: 5, at: at(25))
    try desk.engine.tick(from: 26, to: 31)

    let waiting = try runningOnWaiting()
    try noteRunning(waiting.engine, "Checkout")
    try waiting.engine.startBreak(minutes: 5, at: at(25))
    try waiting.engine.tick(from: 26, to: 31)
    #expect(try waiting.engine.settle(at: at(31)).state == .paused)
    try waiting.engine.resume(at: at(32))

    #expect(try noteLines(desk.context) == ["work ''", "break ''", "work 'Checkout'"])
    #expect(try noteLines(waiting.context) == ["work ''", "break ''", "work 'Checkout'"])
}

@Test func `an issue changed mid-block opens the next entry with the block's note`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.block().note = "Checkout"

    try desk.engine.changeIssue(to: issue415, at: at(41))

    #expect(try noteLines(desk.context) == ["work ''", "work 'Checkout'"])
    #expect(try entryLines(desk.context) == ["work 0–41 ACM-412", "work 41–… ACM-415"])
}

@Test func `the work reopened after a meeting taken keeps the split entry's note, not the block's later one`() throws {
    let desk = try checkoutStarted()
    try noteRunning(desk.engine, "Later")
    let review = meetingEvent(20, 40)

    try desk.engine.take(review, in: desk.acme.id, at: at(50))

    #expect(try noteLines(desk.context) == ["work 'Checkout'", "meeting 'Design review'", "work 'Checkout'"])
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: [AwayAnswer.break, .meeting])
func `the work reopened after time away keeps the split entry's note, and the time away has none`(
    answer: AwayAnswer,
) throws {
    let desk = try checkoutStarted()
    try noteRunning(desk.engine, "Later")
    let away = try askedAway(desk, since: 20, returnedAt: 40, by: .idle)

    try desk.engine.settle(away, as: answer, at: at(41))

    let awayLine = answer == .break ? "break ''" : "meeting ''"
    #expect(try noteLines(desk.context) == ["work 'Checkout'", awayLine, "work 'Checkout'"])
    try expectHistoryKeepsRules(desk.context)
}

@Test func `editing an entry's note leaves the block's alone, and the block's leaves the entry's`() throws {
    let desk = try checkoutStarted()
    let entry = try #require(try entries(desk.context).first)
    var draft = EntryDraft(entry, now: at(10))
    draft.note = "Checkout, payment step"

    try EntryEditor(context: desk.context).update(entry, to: draft, at: at(10))
    #expect(entry.note == "Checkout, payment step")
    #expect(try desk.engine.runningBlock()?.note == "Checkout")

    try noteRunning(desk.engine, "Review")
    try desk.context.save()
    #expect(try entries(desk.restarted().context).map(\.note) == ["Checkout, payment step"])
}
