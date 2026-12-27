import DontBurnCore
import Foundation
import Observation
import SwiftData
import Testing

/// Card #264: the open panel refreshes every second, and its lists are set
/// again only when they changed, so the views that read them do not draw for
/// nothing.
@MainActor
struct CountdownListsTests {
    /// Whether something read under ``read(_:)`` was set again.
    private final class Sets: @unchecked Sendable {
        var happened = false
    }

    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let countdown: Countdown
    private var context: ModelContext {
        container.mainContext
    }

    /// The panel open over the sample data, with a block running, at the sample's time.
    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        countdown = Countdown(container: container, fixedTime: Sample.start)
        let acme = try #require(countdown.workspaces.first)
        countdown.start(acme)
        countdown.isPanelOpen = true
        try #require(countdown.workspaces.count > 1)
        try #require(!countdown.totals.isEmpty)
    }

    /// Whether `property` is set again while `change` runs.
    private func isSet(_ property: KeyPath<Countdown, some Any>, during change: () throws -> Void) rethrows -> Bool {
        let sets = Sets()
        withObservationTracking { _ = countdown[keyPath: property] } onChange: { sets.happened = true }
        try change()
        return sets.happened
    }

    @Test func `seconds with nothing new set neither the workspaces, the presets nor the totals again`() {
        let next = Sample.start.addingTimeInterval(1)

        #expect(!isSet(\.workspaces) { countdown.refresh(at: next) })
        #expect(!isSet(\.presets) { countdown.refresh(at: next.addingTimeInterval(1)) })
        #expect(!isSet(\.totals) { countdown.refresh(at: next.addingTimeInterval(2)) })
        #expect(!isSet(\.trackedToday) { countdown.refresh(at: next.addingTimeInterval(3)) })
        // The panel itself counts down, so it is set each second.
        #expect(isSet(\.panel) { countdown.refresh(at: next.addingTimeInterval(4)) })
    }

    @Test func `the totals are set again once a minute of the running block counts`() {
        #expect(isSet(\.totals) { countdown.refresh(at: Sample.start.addingTimeInterval(61)) })
    }

    @Test func `a workspace archived in Settings leaves the list at the next refresh after the save`() throws {
        let last = try #require(countdown.workspaces.last)

        let isSet = try isSet(\.workspaces) {
            try WorkspaceRoster(context: context).archive(last)
            countdown.refresh(at: Sample.start.addingTimeInterval(1))
        }

        #expect(isSet)
        #expect(!countdown.workspaces.contains(last))
    }

    @Test func `a preset renamed in Settings is offered by its new name after the save`() throws {
        let preset = try #require(try PresetRoster(context: context).presets().first)
        preset.name = "Deep work"
        try context.save()

        countdown.refresh(at: Sample.start.addingTimeInterval(1))

        #expect(countdown.presets.first?.name == "Deep work")
    }
}
