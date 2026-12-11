@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #173: a store of version 11 opens in version 13 with each planned
// break a block of kind break, and every reader shows the day as the same
// plan made in this version does, see PlanModelStoreFixture.swift. A store of
// version 12 that still holds planned breaks, as a stop between the two steps
// leaves it, folds them on its next open. Each store lives in a temporary
// folder that is removed afterwards.

// MARK: - From version 11

@Test func `a store of version 11 keeps every block and folds every break into a block of kind break`() throws {
    try withTemporaryFolder { folder in
        try writeV11Store(in: folder.url)
        let context = try ModelContext(ModelStore.onDisk(in: folder.url))

        #expect(try storeLines(context) == storeLines(v11DayInThisVersion()))
        for sample in v11Blocks {
            let block = try storedRecord(sample.id, in: context)
            #expect(block.kind == .work)
            #expect(block.state == sample.state)
            #expect(block.note.isEmpty)
            #expect(block.entries?.count == sample.work.count)
        }
        #expect(try entries(context).map(\.note) == ["Checkout", ""])
        let lunch = try storedRecord(v11Lunch.id, in: context)
        #expect(lunch.kind == .break)
        #expect(lunch.workspace == nil)
        #expect(lunch.project == nil)
        #expect(lunch.plannedStart == monday(12))
        #expect(lunch.plannedMinutes == 60)
        #expect(lunch.note == "Lunch")
        #expect(lunch.state == .planned)
        #expect(lunch.entries?.isEmpty ?? true)
        let coffee = try storedRecord(v11Coffee.id, in: context)
        #expect(coffee.kind == .break)
        #expect(coffee.state == .done)
        #expect(coffee.isStarted)
        #expect(try storedRecord(v11Unnamed.id, in: context).note == "")
        #expect(try storedRecord(v11Unnamed.id, in: context).state == .planned)
        #expect(try TimerEngine(context: context).runningBlock()?.id == v11RunningGlobex.id)
    }
}

@Test func `every reader shows the migrated day as the same plan made in this version`() throws {
    try withTemporaryFolder { folder in
        try writeV11Store(in: folder.url)
        let migrated = try readerLines(ModelContext(ModelStore.onDisk(in: folder.url)))

        #expect(try migrated == readerLines(v11DayInThisVersion()))
        // The numbers card #153 gives this day, as version 11 showed them.
        #expect(migrated[0] == #"blocks ["Globex 8:15+30", "Acme 15:00+60", "Personal 19:00+60"] "#
            + #"missed ["Globex 8:15+30"] empty false"#)
        #expect(migrated[1] == #"breaks ["Coffee 9:00+15 started", "Lunch 12:00+60", "- 16:30+15"]"#)
        #expect(migrated[5] == "offered Lunch 12:00+60 panel Lunch 12:00+60")
        #expect(migrated[6] == #"ahead ["Acme 15:00+60", "Personal 19:00+60"] "#
            + #"breaks ahead ["Lunch 12:00+60", "- 16:30+15"]"#)
        #expect(migrated[11] == "running \(v11RunningGlobex.id) working")
        // History's plan holds the five blocks and never a break.
        #expect(migrated[12] == #"history ["Globex 8:15+30 missed true", "Acme 9:15+45 missed false", "#
            + #""Globex 11:00+45 missed false", "Acme 15:00+60 missed true", "Personal 19:00+60 missed true"]"#)
        // 9:00–10:00, 10–11 Acme weekly, 11:00–11:45 Globex running, 12–13 lunch, 14–14:30 Globex sync,
        // 15–16 Acme and 16:30–16:45: the taken coffee break still counts in Planned and Breaks.
        #expect(migrated[2] == "summary 480 planned 330 meetings 90 unplanned 150 breaks 90 outside 90")
        #expect(migrated[3] == #"columns ["Acme 60/45", "Globex 45/30"]"#)
        #expect(migrated[4] == "day off false quiet false")
        #expect(migrated[7] == #"today ["block Globex", "planned break Lunch 12:00+60", "meeting Globex sync", "#
            + #""planned Acme 15:00+60", "planned break - 16:30+15", "planned Personal 19:00+60"]"#)
        // Acme is off all day, so its block is not announced, and the taken coffee break never is.
        #expect(migrated[8].hasPrefix(#"announced ["Globex 8:15 \#(v11MissedGlobex.id)", "#
                + #""break 12:00 \#(v11Lunch.id)", "break 16:30 \#(v11Unnamed.id)", "#
                + #""Personal 19:00 \#(v11EveningPersonal.id)"]"#))
        #expect(migrated[9] == "next change \(monday(12))")
        #expect(migrated[10] == #"bar Acme 15:00+60 ["start Acme 15:00+60 allDay"]"#)
    }
}

@Test func `the migrated lunch break is due and offered at noon, and the started one never again`() throws {
    try withTemporaryFolder { folder in
        try writeV11Store(in: folder.url)
        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        func due(at now: Date) throws -> DuePlan {
            try DuePlan(DayOff(mondayMeetings, in: context, now: now, calendar: prague), in: context, calendar: prague)
        }

        let noon = try due(at: monday(12, 5))
        #expect(itemLine(noon.offeredItem) == "Lunch 12:00+60")
        #expect(noon.offeredItem?.isDue(at: monday(12, 5)) == true)
        #expect(alertStartLine(noon.start(fromAlertOf: v11Lunch.id)) == "takeBreak \(v11Lunch.id)")
        // The coffee break was started in version 11: it is taken, so never offered or announced.
        let coffeeTime = try due(at: monday(9, 5))
        #expect(itemLine(coffeeTime.offeredItem) == "Lunch 12:00+60")
        #expect(try !due(at: monday(8, 50)).announcements.contains { $0.block == v11Coffee.id })
        #expect(try due(at: monday(8, 50)).announcements.contains { $0.block == v11Lunch.id })
        #expect(!coffeeTime.breaksAhead.contains { $0.id == v11Coffee.id })
        #expect(alertStartLine(coffeeTime.start(fromAlertOf: v11Coffee.id)) == "notDue")
    }
}

/// What a notification's Start does, as a line: `start <id>`, `takeBreak <id>`, `notDue` or `outOfOffice`.
private func alertStartLine(_ start: DuePlan.AlertStart) -> String {
    switch start {
    case let .start(block): "start \(block.id)"
    case let .takeBreak(plannedBreak): "takeBreak \(plannedBreak.id)"
    case .notDue: "notDue"
    case .outOfOffice: "outOfOffice"
    }
}

@Test func `opening a migrated store again changes nothing`() throws {
    try withTemporaryFolder { folder in
        try writeV11Store(in: folder.url)
        let first = try ModelContext(ModelStore.onDisk(in: folder.url))
        let records = try storeLines(first)
        let readers = try readerLines(first)

        let second = try ModelContext(ModelStore.onDisk(in: folder.url))
        #expect(try storeLines(second) == records)
        #expect(try readerLines(second) == readers)
        #expect(try plannedBreaks(second).count == 3)
    }
}

@Test func `a store of version 11 with nothing planned opens with nothing planned, and reading adds nothing`() throws {
    try withTemporaryFolder { folder in
        try writeV11Store(in: folder.url, isEmpty: true)

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let plan = try DayPlan(mondayMeetings, in: context, now: v11Now)
            let summary = try PlanningDay(mondayMeetings, workingHours: nineToFive, in: context, now: v11Now)
                .summary()
            let due = DuePlan(plan, dayOff: DayOff())
            #expect(plan.isEmpty)
            #expect(due.offeredItem == nil)
            #expect(due.announcements.isEmpty)
            #expect(due.nextChange(after: v11Now) == nil)
            // Only the two meetings are planned.
            #expect(summary.planned == mins(90))
            #expect(summary.breaks == 0)
            #expect(summary.outsideHours == 0)
            #expect(try context.fetchCount(FetchDescriptor<TimeBlock>()) == 0)
            #expect(try context.fetch(FetchDescriptor<Workspace>()).count == 3)
        }
    }
}

// MARK: - From version 12

/// Writes into `folder` a store of version 12 that still holds planned breaks,
/// as a stop between the two steps leaves it: Acme's block planned at 15:00,
/// with a note, the lunch break never started and the coffee break started.
private func writeV12Store(in folder: URL) throws {
    let context = try ModelContext(storeContainer(SchemaV12.self, plan: V12MigrationPlan.self, in: folder))
    let acme = SchemaV12.Workspace(name: "Acme", color: .teal)
    acme.id = v11WorkspaceIDs[0]
    context.insert(acme)
    let block = SchemaV12.TimeBlock(
        workspace: acme, plannedStart: v11PlannedAcme.start, plannedMinutes: v11PlannedAcme.minutes,
    )
    block.id = v11PlannedAcme.id
    block.note = "Checkout"
    context.insert(block)
    for sample in [v11Lunch, v11Coffee] {
        let plannedBreak = SchemaV11.PlannedBreak(
            plannedStart: sample.start, plannedMinutes: sample.minutes, name: sample.name,
        )
        plannedBreak.id = sample.id
        plannedBreak.startedAt = sample.startedAt
        context.insert(plannedBreak)
    }
    try context.save()
}

@Test func `a store of version 12 that still holds breaks folds them on its next open, and none is lost`() throws {
    try withTemporaryFolder { folder in
        try writeV12Store(in: folder.url)
        var records: [String] = []

        for open in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try breakLines(plannedBreaks(context)) == ["Coffee 9:00+15 started", "Lunch 12:00+60"])
            #expect(try plannedBreaks(context).map(\.id) == [v11Coffee.id, v11Lunch.id])
            #expect(try plannedBreaks(context).allSatisfy { $0.workspace == nil && $0.kind == .break })
            let block = try storedRecord(v11PlannedAcme.id, in: context)
            #expect(block.kind == .work)
            #expect(block.state == .planned)
            #expect(block.note == "Checkout")
            #expect(try blockLines(blocks(context)) == ["Acme 15:00+60"])
            if open == 1 {
                records = try storeLines(context)
            } else {
                #expect(try storeLines(context) == records)
            }
        }
    }
}
