@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #178: the undo of an insert, on the day of ``Splitting``, which
// lives in memory only and puts back what the insert cut, or changes
// nothing when the plan changed since.

@MainActor
@Test func `undo puts a split block back as it was and removes the copy and the new item`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)
    let insertion = try splitting.insert(splitting.desk.globex, monday(11, 45), 30)

    try splitting.undo(insertion)

    #expect(try splitting.lines() == ["Acme 11:00+120"])
    #expect(try splitting.day().plan.blocks.map(\.id) == [acme.id])
    #expect(try splitting.summary() == "210/270/0, Acme 120")
    #expect(splitting.choice.item == nil)
}

@MainActor
@Test func `undo brings a replaced block back with its own identifier, project, issue, rhythm and note`() throws {
    let issueDesk = try IssueDesk()
    let splitting = try Splitting(issueDesk.desk)
    try FocusPreset.seedDefaults(into: issueDesk.context)
    let fifty = try issueDesk.desk.seededPreset("50/10")
    let acme = try issueDesk.desk.planner.add(
        issueDesk.desk.acme, at: monday(11), minutes: 120, project: issueDesk.webShop, issue: issue412,
        rhythm: .preset(fifty), on: splitting.meetings, now: morning,
    )
    acme.note = "Checkout redesign"
    try issueDesk.context.save()
    let id = acme.id

    let insertion = try splitting.insert(nil, monday(11), 120)
    #expect(try splitting.stored(id) == nil)
    try splitting.undo(insertion)

    let back = try #require(try splitting.stored(id))
    #expect(try splitting.lines() == ["Acme 11:00+120"])
    #expect(back.isPlanned)
    #expect(back.kind == .work)
    #expect(back.workspace === issueDesk.desk.acme)
    #expect(back.project === issueDesk.webShop)
    #expect(back.issueLink?.issue == issue412)
    #expect(back.issueLink?.trackerAccount === issueDesk.jira)
    #expect(back.focusPreset === fifty)
    #expect(rhythmCopy(of: back) == [50, 10, 0, 0])
    #expect(back.note == "Checkout redesign")
    #expect(try issueDesk.desk.storedBreaks().isEmpty)
}

@MainActor
@Test func `undo puts back both blocks an item trimmed`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 60)
    try splitting.plan(splitting.desk.globex, monday(12), 60)
    let insertion = try splitting.insert(splitting.desk.personal, monday(11, 5), 110)
    #expect(try splitting.lines() == ["Personal 11:05+110"])

    try splitting.undo(insertion)

    #expect(try splitting.lines() == ["Acme 11:00+60", "Globex 12:00+60"])
}

@MainActor
@Test func `undo is refused, changing nothing, once what the insert left changed since`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 120)
    let insertion = try splitting.insert(splitting.desk.globex, monday(11, 45), 30)
    let copy = try #require(try splitting.day().plan.blocks.last)
    try splitting.desk.planner.move(copy, to: monday(12, 30), on: splitting.meetings, now: morning)
    let chosen = splitting.choice.item

    #expect(throws: DayPlanError.insertChanged) {
        try splitting.undo(insertion)
    }
    #expect(try splitting.lines() == ["Acme 11:00+45", "Globex 11:45+30", "Acme 12:30+45"])
    #expect(splitting.choice.item == chosen)
    #expect(chosen != nil)
}

@MainActor
@Test func `undo is refused when the new item was removed or a removed block's workspace is gone`() throws {
    let removed = try Splitting()
    try removed.plan(removed.desk.acme, monday(11), 120)
    let insertion = try removed.insert(removed.desk.globex, monday(11, 45), 30)
    let globex = try #require(try removed.day().plan.blocks.first { $0.workspace === removed.desk.globex })
    try removed.desk.planner.remove(globex)
    #expect(throws: DayPlanError.insertChanged) {
        try removed.undo(insertion)
    }
    #expect(try removed.lines() == ["Acme 11:00+45", "Acme 12:15+45"])

    let gone = try Splitting()
    try gone.plan(gone.desk.acme, monday(11), 120)
    let replaced = try gone.insert(gone.desk.globex, monday(11), 120)
    gone.desk.context.delete(gone.desk.acme)
    try gone.desk.context.save()
    #expect(throws: DayPlanError.insertChanged) {
        try gone.undo(replaced)
    }
    #expect(try gone.lines() == ["Globex 11:00+120"])
}

@MainActor
@Test func `undo is refused when another planned item now takes part of the time it would give back`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 120)
    let insertion = try splitting.insert(splitting.desk.globex, monday(12), 50)
    // The 10 minutes dropped after it are free again.
    try splitting.plan(splitting.desk.personal, monday(12, 50), 10)

    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(12, 50), monday(13))))) {
        try splitting.undo(insertion)
    }
    #expect(try splitting.lines() == ["Acme 11:00+60", "Globex 12:00+50", "Personal 12:50+10"])
}

@MainActor
@Test func `undo of an item that changed no block removes it`() throws {
    let splitting = try Splitting()
    let insertion = try splitting.insert(nil, monday(12), 30)
    #expect(!insertion.changesBlocks)

    try splitting.undo(insertion)

    #expect(try splitting.lines().isEmpty)
}
