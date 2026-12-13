import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #177: the note of a break with nothing running and his last break
/// notes, kept in this Mac's defaults across launches and checked when read
/// back. A countdown frozen at the sample's time over the sample data, with
/// nothing running. Each test has a defaults suite of its own, removed when
/// it ends, never the Dev app's.
@MainActor
struct CountdownBreakNoteTests {
    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let name = "CountdownBreakNoteTests.\(UUID().uuidString)"

    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private func countdown(_ defaults: UserDefaults?, breakNotes: [String] = []) -> Countdown {
        Countdown(container: container, fixedTime: Sample.start, defaults: defaults, breakNotes: breakNotes)
    }

    @Test func `a break with a note keeps it and the picks across launches, and the panel shows it`() throws {
        try withDefaults { defaults in
            let first = countdown(defaults)
            #expect(first.recentBreakNotes.isEmpty)

            first.startBreak(minutes: 15, note: " Walk\n")

            #expect(first.state == .idleBreak)
            #expect(first.panel?.note == "Walk")
            #expect(defaults.string(forKey: "break.idle.note") == "Walk")
            #expect(defaults.stringArray(forKey: "break.recentNotes") == ["Walk"])
            let next = countdown(defaults)
            #expect(next.idleBreak?.note == "Walk")
            #expect(next.panel?.note == "Walk")
            #expect(next.recentBreakNotes == ["Walk"])
        }
    }

    @Test func `a break with no note removes the note kept, and leaves the picks as they were`() throws {
        try withDefaults { defaults in
            let countdown = countdown(defaults)
            countdown.startBreak(minutes: 15, note: "Walk")
            countdown.perform(.breakOrEndBreak)
            // Ended, it is kept as finished, with its note.
            #expect(defaults.string(forKey: "break.idle.note") == "Walk")

            countdown.startBreak(minutes: 5)

            #expect(countdown.panel?.note == "")
            #expect(defaults.object(forKey: "break.idle.note") == nil)
            #expect(defaults.stringArray(forKey: "break.recentNotes") == ["Walk"])
            #expect(self.countdown(defaults).idleBreak?.note == "")
        }
    }

    @Test func `the picks are the last three distinct notes, newest first`() throws {
        try withDefaults { defaults in
            let countdown = countdown(defaults)
            for note in ["Lunch", "Walk", "Coffee", "Walk", "Tea"] {
                countdown.startBreak(minutes: 5, note: note)
                countdown.perform(.breakOrEndBreak)
            }

            #expect(countdown.recentBreakNotes == ["Tea", "Walk", "Coffee"])
            #expect(defaults.stringArray(forKey: "break.recentNotes") == ["Tea", "Walk", "Coffee"])
        }
    }

    @Test func `a planned break started adds its name to the picks, and keeps it as the break's note`() throws {
        try withDefaults { defaults in
            // The sample's lunch break, moved to 10 minutes before the sample's time.
            try SamplePlan.lunch.apply(to: container.mainContext, now: Sample.start)
            let blocks = try container.mainContext.fetch(FetchDescriptor<TimeBlock>())
            let lunch = try #require(blocks.first { $0.kind == .break })
            let countdown = countdown(defaults)

            countdown.start(plannedBreak: lunch)

            #expect(!countdown.lastStepFailed)
            #expect(countdown.panel?.note == "Lunch")
            #expect(countdown.recentBreakNotes == ["Lunch"])
            #expect(defaults.string(forKey: "break.idle.note") == "Lunch")
        }
    }

    @Test func `a refused break leaves the picks as they were`() throws {
        try withDefaults { defaults in
            let countdown = countdown(defaults)

            countdown.startBreak(minutes: 0, note: "Walk")

            #expect(countdown.lastStepFailed)
            #expect(countdown.recentBreakNotes.isEmpty)
            #expect(defaults.object(forKey: "break.recentNotes") == nil)
            #expect(defaults.object(forKey: "break.idle.note") == nil)
        }
    }

    @Test func `damaged values in the defaults are checked when read and replaced`() throws {
        try withDefaults { defaults in
            defaults.set(Sample.start, forKey: "break.idle.start")
            defaults.set(Sample.start.addingTimeInterval(15 * 60), forKey: "break.idle.end")
            defaults.set(42, forKey: "break.idle.note")
            defaults.set([" Lunch ", "", "Lunch", "Walk\nfar", "Tea", "Coffee"], forKey: "break.recentNotes")

            let countdown = countdown(defaults)

            #expect(countdown.idleBreak?.note == "")
            #expect(countdown.recentBreakNotes == ["Lunch", "Walk far", "Tea"])
            #expect(defaults.object(forKey: "break.idle.note") == nil)
            #expect(defaults.stringArray(forKey: "break.recentNotes") == ["Lunch", "Walk far", "Tea"])
        }
    }

    @Test func `a note read back is made one line and cut, and picks of the wrong type give none`() throws {
        try withDefaults { defaults in
            defaults.set(Sample.start, forKey: "break.idle.start")
            defaults.set(Sample.start.addingTimeInterval(15 * 60), forKey: "break.idle.end")
            defaults.set("Walk\n" + String(repeating: "w", count: 300), forKey: "break.idle.note")
            defaults.set("Lunch", forKey: "break.recentNotes")

            let note = try #require(Countdown.storedIdleBreak(in: defaults)?.note)
            #expect(note.count == BreakNote.limit)
            #expect(note.hasPrefix("Walk w"))
            #expect(Countdown.storedBreakNotes(in: defaults).isEmpty)
        }
    }

    @Test func `a note kept without its break's times gives no break`() throws {
        try withDefaults { defaults in
            defaults.set("Walk", forKey: "break.idle.note")

            #expect(Countdown.storedIdleBreak(in: defaults) == nil)
            #expect(countdown(defaults).idleBreak == nil)
        }
    }

    @Test func `without defaults, as with the sample data, the picks start from the notes given, checked`() {
        #expect(countdown(nil, breakNotes: SampleData.breakNotes).recentBreakNotes == ["Lunch", "Walk"])
        #expect(countdown(nil, breakNotes: ["Lunch", " Lunch", "", "Walk", "Tea", "Coffee"]).recentBreakNotes
            == ["Lunch", "Walk", "Tea"])
        #expect(countdown(nil).recentBreakNotes.isEmpty)
    }
}
