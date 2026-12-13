@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #187: which notifications are planned ahead while a planned item may
// start by itself, the setting and the skipped items as they are read back,
// and the sound of a block that waits for the user. See ``AutoStartFixture``.
// Acme is planned at 11:00 for 60 minutes and Globex at 12:00 for 45, both
// announced at their start, and the plan is read at 9:00.

/// The desk with Acme 11:00+60 and Globex 12:00+45, and today's plan read at 9:00.
private func twoBlocks() throws -> (desk: Desk, plan: DuePlan) {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(12), 45)
    return try (desk, autoPlan(desk, at: monday(9)))
}

/// Today's notifications of ``twoBlocks()``, read at 9:00.
private func twoAlerts() throws -> [DueBlockAlert] {
    try twoBlocks().plan.alerts(notifying: .standard)
}

/// The workspaces of `alerts`, in order.
private func names(_ alerts: [DueBlockAlert]) -> [String] {
    alerts.map(\.workspace)
}

// MARK: - Planned ahead

@Test func `at their time no "is due" notification is planned for an item that starts once nothing runs`() throws {
    let alerts = try twoAlerts()
    let rule = autoRule(.atTheirTime)

    #expect(names(rule.scheduledAhead(alerts, runsOut: nil)).isEmpty)
    // Acme is due while a block runs until 11:30, so it is offered and announced as today.
    #expect(names(autoRule(.atTheirTime, timer: .working).scheduledAhead(alerts, runsOut: monday(11, 30))) == ["Acme"])
    #expect(names(autoRule(.atTheirTime, timer: .working).scheduledAhead(alerts, runsOut: monday(11))).isEmpty)
    #expect(names(autoRule(.atTheirTime, timer: .paused).scheduledAhead(alerts, runsOut: monday(11, 30)))
        == ["Acme", "Globex"])
}

@Test
func `when the block before ends, only the item due as what runs runs out goes without its notification`() throws {
    let (desk, plan) = try twoBlocks()
    let alerts = plan.alerts(notifying: .standard)
    let running = autoRule(.whenBlockEnds, timer: .working)

    #expect(names(autoRule(.whenBlockEnds).scheduledAhead(alerts, runsOut: nil)) == ["Acme", "Globex"])
    #expect(names(running.scheduledAhead(alerts, runsOut: monday(12))) == ["Acme"])
    #expect(names(running.scheduledAhead(alerts, runsOut: monday(11, 30))) == ["Acme", "Globex"])
    #expect(names(autoRule(.whenBlockEnds, timer: .paused).scheduledAhead(alerts, runsOut: monday(12)))
        == ["Acme", "Globex"])
    let globex = try #require(autoPlan(desk, at: monday(9)).plan.blocks.first { $0.workspace === desk.globex })
    #expect(names(autoRule(.whenBlockEnds, timer: .working, skipped: [globex.id])
            .scheduledAhead(alerts, runsOut: monday(12))) == ["Acme", "Globex"])
}

@Test func `the end of what runs is not planned ahead only while a due item may start right then`() throws {
    let (desk, plan) = try twoBlocks()
    let globex = try #require(plan.plan.blocks.first { $0.workspace === desk.globex })

    for setting in startingSettings {
        #expect(autoRule(setting).startsAfterRunOut(at: monday(12), in: plan))
        #expect(autoRule(setting).startsAfterRunOut(at: monday(12, 30), in: plan))
        #expect(!autoRule(setting).startsAfterRunOut(at: monday(10, 30), in: plan))
        #expect(!autoRule(setting).startsAfterRunOut(at: monday(12, 45), in: plan))
        #expect(!autoRule(setting, skipped: [globex.id]).startsAfterRunOut(at: monday(12), in: plan))
    }
    #expect(!autoRule(.ask).startsAfterRunOut(at: monday(12), in: plan))
    // Held by a counted meeting past the run-out, it does not start then, so the end is announced.
    let sync = calendarEvent("Globex sync", monday(12), monday(12, 20), in: globexProjects)
    let held = try autoPlan(desk, [sync], at: monday(9))
    #expect(!autoRule(.atTheirTime).startsAfterRunOut(at: monday(12, 10), in: held))
}

@Test func `a block that waits for his return plays no sound at its moment, every other one does`() throws {
    let desk = try twoBlocks().desk
    let plan = try autoPlan(desk, at: monday(11) + 10)
    let acme = try #require(plan.plan.blocks.first { $0.workspace === desk.acme })

    #expect(plan.isAnnounced(since: monday(11) - 5))
    #expect(!plan.isAnnounced(since: monday(11) - 5, except: acme.id))
    #expect(plan.isAnnounced(since: monday(11) - 5, except: UUID()))
}

// MARK: - The setting

@Test func `the setting reads its three values, and Ask for nothing, an unknown value or one too long`() {
    #expect(AutoStart.Setting(stored: "ask") == .ask)
    #expect(AutoStart.Setting(stored: "whenBlockEnds") == .whenBlockEnds)
    #expect(AutoStart.Setting(stored: "atTheirTime") == .atTheirTime)
    #expect(AutoStart.Setting(stored: nil) == .ask)
    #expect(AutoStart.Setting(stored: "AtTheirTime") == .ask)
    #expect(AutoStart.Setting(stored: "") == .ask)
    #expect(AutoStart.Setting(stored: String(repeating: "a", count: 10000)) == .ask)

    #expect(AutoStart.Setting(launchArgument: "atTheirTime") == .atTheirTime)
    #expect(AutoStart.Setting(launchArgument: nil) == nil)
    #expect(AutoStart.Setting(launchArgument: "always") == nil)
    #expect(AutoStart.Setting(launchArgument: "atTheirTime     ") == nil)
}

// MARK: - The skipped items, read back

@Test func `the skipped items read back keep only UUID text with a date, and drop everything else`() {
    let now = monday(11)
    let kept = UUID()
    let other = UUID()
    let noDate = UUID()
    let number = UUID()
    let ended = UUID()
    let endsNow = UUID()
    let value: [String: Any] = [
        kept.uuidString: monday(12),
        other.uuidString.lowercased(): monday(13),
        "not a uuid at all, but 36 bytes long": monday(12),
        kept.uuidString + "-": monday(12),
        "{\(UUID().uuidString)}": monday(12),
        noDate.uuidString: "12:00",
        number.uuidString: 42,
        ended.uuidString: monday(10),
        endsNow.uuidString: now,
    ]

    #expect(AutoStart.skips(readBack: value, at: now) == [kept: monday(12), other: monday(13)])
    #expect(AutoStart.skips(readBack: nil, at: now).isEmpty)
    #expect(AutoStart.skips(readBack: "a string", at: now).isEmpty)
    #expect(AutoStart.skips(readBack: [kept.uuidString], at: now).isEmpty)
    #expect(AutoStart.skips(readBack: [1: monday(12)], at: now).isEmpty)
}

@Test func `the skipped items keep at most 64, those that end last, and none whose end passed`() {
    let now = monday(9)
    let ids = (0 ..< 70).map { _ in UUID() }
    let skips = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, now + Double($0 + 1) * 60) })

    let kept = AutoStart.kept(skips, at: now)

    #expect(kept.count == AutoStart.skipLimit)
    #expect(Set(kept.keys) == Set(ids.suffix(64)))
    #expect(AutoStart.kept(skips, at: now + 70 * 60).isEmpty)
    #expect(AutoStart.kept(skips, at: now + 10 * 60).count == 60)
    #expect(AutoStart.kept([:], at: now).isEmpty)
}
