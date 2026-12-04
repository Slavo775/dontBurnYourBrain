import DontBurnCore
import Foundation
import SwiftData
import Testing

/// When a start asks for the permission to notify: only while the panel is
/// open, whose line under the actions gives the reason, and only when the
/// start worked. A start from the command bar or the right-click menu has the
/// panel closed.
@MainActor
struct CountdownPermissionTests {
    /// The three ways a block or a break starts, as the panel, the menu and the command bar make them.
    enum Start: String, CaseIterable, CustomTestStringConvertible {
        case block
        case breakWithNothingRunning
        case plannedBreak

        var testDescription: String {
            rawValue
        }
    }

    /// How often the countdown asked.
    @MainActor
    final class Asks {
        var count = 0
    }

    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let countdown: Countdown
    private let asks = Asks()

    /// A countdown frozen at the sample's time over the sample data, with
    /// nothing running and the panel closed, that counts its asks instead of
    /// asking macOS.
    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        countdown = Countdown(container: container, fixedTime: Sample.start)
        let counter = asks
        countdown.askPermission = { counter.count += 1 }
        try #require(countdown.state == .idle)
        try #require(countdown.workspaces.first?.name == "Acme")
        try #require(!countdown.isPanelOpen)
    }

    /// Makes `start`, one that works or one the timer refuses. A planned
    /// break works only while a block runs, and fails with nothing running.
    private func make(_ start: Start, failing: Bool) throws {
        let acme = try #require(countdown.workspaces.first)
        switch (start, failing) {
        case (.block, false): countdown.start(acme)
        case (.block, true): countdown.startBlock { try $0.start(acme, minutes: 0, at: $1) }
        case (.breakWithNothingRunning, false): countdown.startBreak(minutes: 5)
        case (.breakWithNothingRunning, true): countdown.startBreak(minutes: 0)
        case (.plannedBreak, _): countdown.startPlannedBreak(minutes: 5)
        }
    }

    @Test(arguments: Start.allCases)
    func `a start with the panel closed does not ask`(start: Start) throws {
        if start == .plannedBreak {
            try countdown.start(#require(countdown.workspaces.first))
        }

        try make(start, failing: false)

        #expect(!countdown.lastStepFailed)
        #expect(countdown.state != .idle)
        #expect(asks.count == 0)
    }

    /// The planned break also shows that the next start in the panel asks
    /// after a start with the panel closed did not.
    @Test(arguments: Start.allCases)
    func `a start with the panel open asks once, and opening the panel does not`(start: Start) throws {
        if start == .plannedBreak {
            try countdown.start(#require(countdown.workspaces.first))
        }
        countdown.isPanelOpen = true
        #expect(asks.count == 0)

        try make(start, failing: false)

        #expect(!countdown.lastStepFailed)
        #expect(countdown.state != .idle)
        #expect(asks.count == 1)
    }

    @Test(arguments: Start.allCases)
    func `a start that failed does not ask, even with the panel open`(start: Start) throws {
        countdown.isPanelOpen = true

        try make(start, failing: true)

        #expect(countdown.lastStepFailed)
        #expect(countdown.state == .idle)
        #expect(asks.count == 0)
    }

    @Test
    func `a start that works after a failed one asks`() throws {
        countdown.isPanelOpen = true
        countdown.startBreak(minutes: 0)
        try #require(countdown.lastStepFailed)

        try countdown.start(#require(countdown.workspaces.first))

        #expect(!countdown.lastStepFailed)
        #expect(asks.count == 1)
    }
}
