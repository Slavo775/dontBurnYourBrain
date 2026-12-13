@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #178: a block or a break put inside a planned block, which splits
// around it, and its undo. Monday 7 December 2026 in Prague, planned at 8:00
// unless said, the working day from 9:00 to 17:00, with Acme weekly from 10
// to 11 and Globex sync from 14 to 14:30. Acme plans two hours from 11 to 13
// in most tests. Acme's default length is 60 minutes, Globex's 45 and Personal's 25.

private let insertMeetings = [
    calendarEvent("Acme weekly", monday(10), monday(11)),
    calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects),
]

/// Today's plan as the timeline and its form change it.
@MainActor
struct Splitting {
    let desk: Desk
    /// Monday's meetings in the desk's calendars, read once, so a test may delete a workspace.
    let meetings: MeetingDay
    let choice = PlanChoice()
    var now = morning

    init(_ desk: Desk? = nil) throws {
        let desk = try desk ?? Desk()
        self.desk = desk
        meetings = desk.day(insertMeetings)
    }

    /// The day as Today reads it again after each change.
    func day() throws -> PlanningDay {
        try PlanningDay(meetings, workingHours: nineToFive, in: desk.context, now: now)
    }

    /// Plans `workspace` from `start` for `minutes`, at 8:00.
    @discardableResult
    func plan(_ workspace: Workspace, _ start: Date, _ minutes: Int) throws -> TimeBlock {
        try desk.planner.add(workspace, at: start, minutes: minutes, on: meetings, now: morning)
    }

    /// The draft of a block of `workspace` from `start` for `minutes`, or of
    /// a break named `name` with no workspace.
    func draft(_ workspace: Workspace?, _ start: Date, _ minutes: Int, name: String = "Walk") -> PlanDraft {
        PlanDraft(
            isBreak: workspace == nil, start: start, minutes: minutes, workspace: workspace, project: nil,
            issue: nil, rhythm: .workspaceDefault, name: workspace == nil ? name : "",
        )
    }

    /// Adds the item of ``draft(_:_:_:name:)`` as the form's Add does.
    @discardableResult
    func insert(_ workspace: Workspace?, _ start: Date, _ minutes: Int) throws -> PlanInsertion {
        try choice.add(draft(workspace, start, minutes), on: day(), planner: desk.planner, now: now)
    }

    /// What the form names before Add for the same item.
    func cuts(_ workspace: Workspace?, _ start: Date, _ minutes: Int) throws -> [String] {
        try day().cuts(of: draft(workspace, start, minutes)).map(cutLine)
    }

    func undo(_ insertion: PlanInsertion) throws {
        try choice.undo(insertion, planner: desk.planner, now: now)
    }

    /// The day's blocks and breaks in time order, as `Acme 11:00+45` and `Walk 11:45+30`.
    func lines() throws -> [String] {
        let plan = try day().plan
        let blocks = plan.blocks.map { (start: $0.plannedStart, line: blockLine($0)) }
        let breaks = plan.breaks.map { (start: $0.plannedStart, line: breakLine($0)) }
        return (blocks + breaks).sorted { $0.start < $1.start }.map(\.line)
    }

    /// The summary as `planned/unplanned/breaks` in minutes, then each row as `workspace planned`.
    func summary() throws -> String {
        let summary = try day().summary()
        let rows = summary.workspaces.map { "\($0.workspace.name) \(Int($0.planned / 60))" }
        let totals = [summary.planned, summary.unplanned, summary.breaks].map { String(Int($0 / 60)) }
        return ([totals.joined(separator: "/")] + rows).joined(separator: ", ")
    }

    /// The stored block whose identifier is `id`, or `nil` once it is gone.
    func stored(_ id: UUID) throws -> TimeBlock? {
        try desk.context.fetch(FetchDescriptor<TimeBlock>()).first { $0.id == id }
    }
}

private func clock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

/// `cut` as `Acme split 11:00–11:45 12:15–13:00 dropped 0+0`, `-` for a part that does not stay, then
/// the minutes dropped before and after the new item.
func cutLine(_ cut: PlanCut) -> String {
    let parts = [cut.before, cut.after].map { $0.map { "\(clock($0.start))–\(clock($0.end))" } ?? "-" }
    let name = cut.block.workspace?.name ?? "-"
    return "\(name) \(cut.effect) \(parts.joined(separator: " ")) dropped \(cut.droppedBefore)+\(cut.droppedAfter)"
}

// MARK: - The two examples of the card

@MainActor
@Test func `half an hour of Globex inside two hours of Acme gives Acme, Globex and Acme, and the sums hold`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)
    #expect(try splitting.summary() == "210/270/0, Acme 120")

    #expect(try splitting.cuts(splitting.desk.globex, monday(11, 45), 30)
        == ["Acme split 11:00–11:45 12:15–13:00 dropped 0+0"])
    let insertion = try splitting.insert(splitting.desk.globex, monday(11, 45), 30)

    #expect(try splitting.lines() == ["Acme 11:00+45", "Globex 11:45+30", "Acme 12:15+45"])
    #expect(insertion.changesBlocks)
    // Acme keeps its record and start for the part before, and a new one takes the part after.
    let blocks = try splitting.day().plan.blocks
    #expect(blocks[0].id == acme.id)
    #expect(blocks[2].id != acme.id)
    #expect(blocks.allSatisfy { $0.keptPlannedStart == nil && $0.keptPlannedMinutes == nil && $0.isPlanned })
    // Planned and free time stay, and Acme's 30 minutes went to Globex.
    #expect(try splitting.summary() == "210/270/0, Acme 90, Globex 30")
    #expect(splitting.choice.item == .block(blocks[1].id))
}

@MainActor
@Test func `a break inside two hours of Acme splits it the same way, and its time moves to Breaks`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 120)

    #expect(try splitting.cuts(nil, monday(11, 45), 30) == ["Acme split 11:00–11:45 12:15–13:00 dropped 0+0"])
    let insertion = try splitting.insert(nil, monday(11, 45), 30)

    #expect(try splitting.lines() == ["Acme 11:00+45", "Walk 11:45+30", "Acme 12:15+45"])
    #expect(insertion.changesBlocks)
    guard case let .plannedBreak(walk) = insertion.item else {
        Issue.record("The insert added no break")
        return
    }
    #expect(walk.workspace == nil)
    #expect(try splitting.summary() == "210/270/30, Acme 90")
    #expect(splitting.choice.item == .plannedBreak(walk.id))
}

// MARK: - Every place the new item can take

@MainActor
@Test func `the copy after the new item keeps the project, its own link to the issue, its rhythm and note`() throws {
    let issueDesk = try IssueDesk()
    let splitting = try Splitting(issueDesk.desk)
    try FocusPreset.seedDefaults(into: issueDesk.context)
    let fifty = try issueDesk.desk.seededPreset("50/10")
    let acme = try issueDesk.desk.planner.add(
        issueDesk.desk.acme, at: monday(11), minutes: 120, project: issueDesk.webShop, issue: issue412,
        rhythm: .preset(fifty), on: splitting.meetings, now: morning,
    )
    acme.note = "Checkout redesign"
    acme.resumesAfterBreak = false
    try issueDesk.context.save()

    try splitting.insert(issueDesk.desk.globex, monday(11, 45), 30)
    let copy = try #require(try splitting.day().plan.blocks.last)

    #expect(blockLine(copy) == "Acme 12:15+45")
    #expect(copy.workspace === issueDesk.desk.acme)
    #expect(copy.project === issueDesk.webShop)
    #expect(copy.issueLink?.issue == issue412)
    #expect(copy.issueLink?.trackerAccount === issueDesk.jira)
    #expect(copy.issueLink !== acme.issueLink)
    #expect(acme.issueLink?.issue == issue412)
    #expect(copy.focusPreset === fifty)
    #expect(rhythmCopy(of: copy) == rhythmCopy(of: acme))
    #expect(rhythmCopy(of: copy) == [50, 10, 0, 0])
    #expect(!copy.resumesAfterBreak)
    #expect(copy.note == "Checkout redesign")
    #expect(acme.note == "Checkout redesign")
    #expect(copy.keptPlannedStart == nil && copy.keptPlannedMinutes == nil)
}

@MainActor
@Test func `at the block's start it moves to the item's end, and a part before under 15 minutes is dropped`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)

    #expect(try splitting.cuts(splitting.desk.globex, monday(11), 30) == ["Acme shorten - 11:30–13:00 dropped 0+0"])
    #expect(try splitting.cuts(splitting.desk.globex, monday(11, 10), 30)
        == ["Acme shorten - 11:40–13:00 dropped 10+0"])
    try splitting.insert(splitting.desk.globex, monday(11, 10), 30)

    #expect(try splitting.lines() == ["Globex 11:10+30", "Acme 11:40+80"])
    #expect(try splitting.day().plan.blocks.last?.id == acme.id)
    // The 10 minutes dropped leave the plan.
    #expect(try splitting.summary() == "200/280/0, Acme 80, Globex 30")
}

@MainActor
@Test func `at the block's end it keeps its start and shortens, and a part after under 15 minutes is dropped`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)

    #expect(try splitting.cuts(nil, monday(12, 30), 30) == ["Acme shorten 11:00–12:30 - dropped 0+0"])
    #expect(try splitting.cuts(nil, monday(12), 50) == ["Acme shorten 11:00–12:00 - dropped 0+10"])
    try splitting.insert(nil, monday(12), 50)

    #expect(try splitting.lines() == ["Acme 11:00+60", "Walk 12:00+50"])
    #expect(try splitting.day().plan.blocks.map(\.id) == [acme.id])
    #expect(try splitting.summary() == "200/280/50, Acme 60")
}

@MainActor
@Test func `over the whole block, or leaving two parts under 15 minutes, the block is replaced`() throws {
    let whole = try Splitting()
    try whole.plan(whole.desk.acme, monday(11), 120)
    #expect(try whole.cuts(whole.desk.globex, monday(11), 120) == ["Acme replace - - dropped 0+0"])
    // Longer than the block too.
    #expect(try whole.cuts(whole.desk.globex, monday(11), 150) == ["Acme replace - - dropped 0+0"])
    try whole.insert(whole.desk.globex, monday(11), 150)
    #expect(try whole.lines() == ["Globex 11:00+150"])

    let both = try Splitting()
    try both.plan(both.desk.acme, monday(11), 120)
    #expect(try both.cuts(both.desk.personal, monday(11, 10), 100) == ["Acme replace - - dropped 10+10"])
    // Each part is named on its own, never as a sum.
    #expect(try both.cuts(both.desk.personal, monday(11, 5), 105) == ["Acme replace - - dropped 5+10"])
    try both.insert(both.desk.personal, monday(11, 10), 100)
    #expect(try both.lines() == ["Personal 11:10+100"])
    #expect(try both.summary() == "190/290/0, Personal 100")
}

@MainActor
@Test func `an item over two blocks trims each by its own rule`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 60)
    try splitting.plan(splitting.desk.globex, monday(12), 60)

    #expect(try splitting.cuts(splitting.desk.personal, monday(11, 30), 60) == [
        "Acme shorten 11:00–11:30 - dropped 0+0", "Globex shorten - 12:30–13:00 dropped 0+0",
    ])
    #expect(try splitting.cuts(splitting.desk.personal, monday(11, 5), 110) == [
        "Acme replace - - dropped 5+0", "Globex replace - - dropped 0+5",
    ])
    try splitting.insert(splitting.desk.personal, monday(11, 30), 60)

    #expect(try splitting.lines() == ["Acme 11:00+30", "Personal 11:30+60", "Globex 12:30+30"])
}

@MainActor
@Test func `nothing in the way: no cut, an item that changes no block, and a block next to it stays`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 120)

    // Touching is not overlapping.
    #expect(try splitting.cuts(splitting.desk.globex, monday(13), 30).isEmpty)
    #expect(try splitting.cuts(splitting.desk.globex, monday(15), 0).isEmpty)
    let insertion = try splitting.insert(splitting.desk.globex, monday(13), 30)

    #expect(!insertion.changesBlocks)
    #expect(try splitting.lines() == ["Acme 11:00+120", "Globex 13:00+30"])
}

// MARK: - A due block, and what is refused

@MainActor
@Test func `a due block keeps its start and stays due, and drops a part before under 15 minutes`() throws {
    var splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)
    splitting.now = monday(11, 20)

    #expect(throws: DayPlanError.startInPast) {
        try splitting.insert(splitting.desk.globex, monday(11, 10), 30)
    }
    #expect(try splitting.lines() == ["Acme 11:00+120"])
    try splitting.insert(splitting.desk.globex, monday(11, 30), 30)
    #expect(try splitting.lines() == ["Acme 11:00+30", "Globex 11:30+30", "Acme 12:00+60"])
    #expect(try splitting.day().plan.due?.id == acme.id)

    var early = try Splitting()
    let block = try early.plan(early.desk.acme, monday(11), 120)
    early.now = monday(11, 2)
    #expect(try early.cuts(early.desk.globex, monday(11, 5), 30) == ["Acme shorten - 11:35–13:00 dropped 5+0"])
    try early.insert(early.desk.globex, monday(11, 5), 30)
    #expect(try early.lines() == ["Globex 11:05+30", "Acme 11:35+85"])
    #expect(!block.isDue(at: early.now))
}

@MainActor
@Test func `an inserted break is refused in a break's words, and a block on the same path in a block's`() throws {
    var splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 120)
    splitting.now = monday(11, 20)
    let globex = splitting.desk.globex

    #expect(throws: DayPlanError.breakStartInPast) { try splitting.insert(nil, monday(11, 10), 30) }
    #expect(throws: DayPlanError.startInPast) { try splitting.insert(globex, monday(11, 10), 30) }
    #expect(throws: DayPlanError.breakInvalidMinutes) { try splitting.insert(nil, monday(11, 30), 0) }
    #expect(throws: DayPlanError.invalidMinutes) { try splitting.insert(globex, monday(11, 30), 0) }
    #expect(throws: DayPlanError.breakOutsideDay) { try splitting.insert(nil, monday(23, 30), 60) }
    #expect(throws: DayPlanError.outsideDay) { try splitting.insert(globex, monday(23, 30), 60) }
    #expect(try splitting.lines() == ["Acme 11:00+120"])
}

@MainActor
@Test func `a running block, a planned break or a meeting in the way is refused, and nothing changes`() throws {
    var splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(12), 90)
    try splitting.desk.addBreak(monday(13, 30), 30, on: splitting.meetings)
    try splitting.desk.engine.start(splitting.desk.globex, minutes: 60, at: monday(11))
    splitting.now = monday(11, 10)
    let before = try splitting.lines()

    #expect(throws: DayPlanError.inTheWay(.runningBlock(stretch(monday(11), monday(12))))) {
        try splitting.insert(splitting.desk.personal, monday(11, 45), 30)
    }
    #expect(try splitting.day().plan.runningWorkspace === splitting.desk.globex)
    #expect(throws: DayPlanError.inTheWay(.plannedBreak(stretch(monday(13, 30), monday(14))))) {
        try splitting.insert(splitting.desk.personal, monday(13, 15), 30)
    }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(14), monday(14, 30))))) {
        try splitting.insert(nil, monday(13), 75)
    }
    #expect(try splitting.lines() == before)
    #expect(before == ["Acme 12:00+90", "Lunch 13:30+30"])
}
