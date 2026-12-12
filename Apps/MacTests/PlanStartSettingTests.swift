import DontBurnCore
import Foundation
import Testing

/// Card #187: the setting "Start planned blocks" and the items that never
/// start by themselves, kept in this Mac's defaults, and the text of a
/// start's notification. Each test with defaults has a suite of its own,
/// removed when it ends.
@MainActor
struct PlanStartSettingTests {
    private let name = "PlanStartSettingTests.\(UUID().uuidString)"
    private let now = Sample.start

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    // MARK: - The setting

    @Test func `the setting is Ask with nothing kept, in memory, or for a value it does not know`() throws {
        #expect(StartPlannedSetting(defaults: nil).value == .ask)
        try withDefaults { defaults in
            #expect(StartPlannedSetting(defaults: defaults).value == .ask)
            defaults.set("sometimes", forKey: StartPlannedSetting.key)
            #expect(StartPlannedSetting(defaults: defaults).value == .ask)
            defaults.set(42, forKey: StartPlannedSetting.key)
            #expect(StartPlannedSetting(defaults: defaults).value == .ask)
        }
    }

    @Test func `a chosen value is kept as plan.startPlanned and read again, and each change is reported`() throws {
        try withDefaults { defaults in
            let setting = StartPlannedSetting(defaults: defaults)
            var changes = 0
            setting.onChange = { changes += 1 }

            setting.value = .whenBlockEnds

            #expect(defaults.string(forKey: "plan.startPlanned") == "whenBlockEnds")
            #expect(changes == 1)
            #expect(StartPlannedSetting(defaults: defaults).value == .whenBlockEnds)
        }
    }

    @Test func `the launch argument's value counts for that launch and is never stored`() throws {
        try withDefaults { defaults in
            defaults.set("whenBlockEnds", forKey: StartPlannedSetting.key)

            #expect(StartPlannedSetting(defaults: defaults, launchValue: .atTheirTime).value == .atTheirTime)
            #expect(defaults.string(forKey: StartPlannedSetting.key) == "whenBlockEnds")
        }
        #expect(StartPlannedSetting(defaults: nil, launchValue: .atTheirTime).value == .atTheirTime)
    }

    // MARK: - The skipped items

    @Test func `a skipped item is kept as planStarts.skipped until its planned end and read again at launch`() throws {
        try withDefaults { defaults in
            let id = UUID()
            let starts = PlanStarts(defaults: defaults)
            starts.skip([id: now + 600], at: now)

            #expect(defaults.dictionary(forKey: "planStarts.skipped") as? [String: Date] == [id.uuidString: now + 600])
            #expect(starts.rule.skipped == [id])

            let relaunched = PlanStarts(defaults: defaults)
            relaunched.noteLaunch(at: now + 60, running: nil)
            #expect(relaunched.rule.skipped == [id])

            // Once its end passed, it is dropped, and with none left the key goes.
            let later = PlanStarts(defaults: defaults)
            later.noteLaunch(at: now + 600, running: nil)
            #expect(later.rule.skipped.isEmpty)
            #expect(defaults.object(forKey: PlanStarts.skippedKey) == nil)
        }
    }

    @Test func `a damaged list of skipped items is cleaned at launch, and anything else is removed`() throws {
        try withDefaults { defaults in
            let id = UUID()
            defaults.set([id.uuidString: now + 600, "not an id": now + 600, UUID().uuidString: "noon"],
                         forKey: PlanStarts.skippedKey)
            PlanStarts(defaults: defaults).noteLaunch(at: now, running: nil)
            #expect(defaults.dictionary(forKey: PlanStarts.skippedKey) as? [String: Date] == [id.uuidString: now + 600])

            defaults.set("damaged", forKey: PlanStarts.skippedKey)
            let starts = PlanStarts(defaults: defaults)
            starts.noteLaunch(at: now, running: nil)
            #expect(starts.rule.skipped.isEmpty)
            #expect(defaults.object(forKey: PlanStarts.skippedKey) == nil)
        }
    }

    @Test func `without defaults, as with the sample data, the skipped items stay in memory`() {
        let starts = PlanStarts()
        let id = UUID()
        starts.skip([id: now + 600], at: now)
        #expect(starts.rule.skipped == [id])
    }

    // MARK: - The notification's text

    @Test func `a start's notification says what started and until when, and what ran out into it`() {
        let until = now + 3600
        let time = until.formatted(date: .omitted, time: .shortened)
        func text(_ started: PlanStartNotice.Item, ended: PlanStartNotice.Item? = nil) -> (String, String) {
            let canUndo = started != .plannedBreak
            return PlanStartNotice(started: started, until: until, ended: ended, item: UUID(), canUndo: canUndo).text
        }

        let undoBody = "Your plan started it. Undo works for 5 minutes."
        #expect(text(.block("Globex")) == ("Globex started, until \(time)", undoBody))
        #expect(text(.block("Globex"), ended: .block("Acme")).0 == "Acme ended. Globex started, until \(time)")
        #expect(text(.block("Globex"), ended: .plannedBreak).0 == "Break ended. Globex started, until \(time)")
        let breakText = ("Acme ended. Break started, until \(time)", "Your plan started it.")
        #expect(text(.plannedBreak, ended: .block("Acme")) == breakText)
        // A blank workspace name names none.
        #expect(text(.block("  ")).0 == "Planned block started, until \(time)")
        #expect(text(.block("Globex"), ended: .block("")).0 == "Block ended. Globex started, until \(time)")
    }
}
