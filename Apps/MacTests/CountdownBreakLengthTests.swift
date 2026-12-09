import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #153: the last "Break for" length, which a new planned break opens
/// with. A countdown frozen at the sample's time over the sample data, with
/// nothing running. Each test that keeps it across launches has a defaults
/// suite of its own, removed when it ends.
@MainActor
struct CountdownBreakLengthTests {
    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let name = "CountdownBreakLengthTests.\(UUID().uuidString)"

    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test func `a fresh start has no last length, and Break for preselects the default`() throws {
        let countdown = Countdown(container: container, fixedTime: Sample.start)

        #expect(countdown.lastBreakMinutes == nil)
        #expect(countdown.breakMinutes == TimerEngine.defaultBreakMinutes)
        try withDefaults { defaults in
            let kept = Countdown(container: container, fixedTime: Sample.start, defaults: defaults)
            #expect(kept.lastBreakMinutes == nil)
        }
    }

    @Test func `a Break for length becomes the last, and one it does not offer, or a planned break, does not`() {
        let countdown = Countdown(container: container, fixedTime: Sample.start)

        countdown.startBreak(minutes: 15)
        #expect(countdown.state == .idleBreak)
        #expect(countdown.lastBreakMinutes == 15)

        countdown.startBreak(minutes: 20)
        #expect(countdown.lastBreakMinutes == 15)
        countdown.startPlannedBreak(minutes: 60)
        #expect(countdown.lastBreakMinutes == 15)
    }

    @Test func `the last length is kept across launches, and one Break for does not offer is ignored`() throws {
        try withDefaults { defaults in
            let countdown = Countdown(container: container, fixedTime: Sample.start, defaults: defaults)
            countdown.startBreak(minutes: 30)
            #expect(countdown.lastBreakMinutes == 30)
            #expect(defaults.integer(forKey: Countdown.breakMinutesKey) == 30)
            #expect(Countdown(container: container, fixedTime: Sample.start, defaults: defaults).lastBreakMinutes == 30)

            for damaged in [20, 0, -15, 90] {
                defaults.set(damaged, forKey: Countdown.breakMinutesKey)
                let restored = Countdown(container: container, fixedTime: Sample.start, defaults: defaults)
                #expect(restored.lastBreakMinutes == nil, "\(damaged)")
            }
        }
    }
}
