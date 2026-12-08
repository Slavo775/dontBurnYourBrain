@testable import DontBurnCore
import Foundation
import Testing

// Card #134: the notifications of planned blocks that are due, one per block,
// replaced as the timer's are, so none is lost on its way to the screen (card
// #76), and the one sound a tick plays when a planned block and the timer
// both have a moment.

/// Two planned blocks, Acme's and Globex's.
private let acmeBlock = UUID()
private let globexBlock = UUID()

/// The announcement of `block`, in `workspace`, `seconds` after nine, for an hour from then.
private func due(
    _ block: UUID, _ seconds: TimeInterval, workspace: String = "Acme", planned: DateInterval? = nil,
) -> DueBlockAlert {
    let moment = nine.addingTimeInterval(seconds)
    return DueBlockAlert(
        block: block, date: moment, workspace: workspace,
        planned: planned ?? DateInterval(start: moment, duration: 3600),
    )
}

/// The instant `seconds` after nine.
private func second(_ seconds: TimeInterval) -> Date {
    nine.addingTimeInterval(seconds)
}

struct DueAlertChangeTests {
    private let acme = due(acmeBlock, 60)
    private let globex = due(globexBlock, 1800, workspace: "Globex")

    @Test func `the same announcements ask for no change, one more, one fewer or none do`() {
        #expect(!DueBlockAlert.isChange(from: [acme, globex], to: [acme, globex], at: second(10)))
        #expect(DueBlockAlert.isChange(from: [acme], to: [acme, globex], at: second(10)))
        #expect(DueBlockAlert.isChange(from: [acme, globex], to: [globex], at: second(10)))
        #expect(DueBlockAlert.isChange(from: [acme], to: [], at: second(10)))
        #expect(!DueBlockAlert.isChange(from: [], to: [], at: second(10)))
    }

    @Test(arguments: [60.0, 60.5, 60.999])
    func `an announcement whose moment came less than a second ago is left out of the compare`(now: TimeInterval) {
        #expect(!DueBlockAlert.isChange(from: [acme, globex], to: [globex], at: second(now)))
    }

    @Test(arguments: [59.999, 61, 120])
    func `an announcement whose moment lies ahead, or came a second or more ago, still counts`(now: TimeInterval) {
        #expect(DueBlockAlert.isChange(from: [acme, globex], to: [globex], at: second(now)))
    }

    @Test func `the block, its workspace, its planned time and its rounded second make another notification`() {
        let changed = [
            due(UUID(), 60),
            due(acmeBlock, 60, workspace: "Globex"),
            due(acmeBlock, 60, planned: DateInterval(start: second(60), duration: 1800)),
            due(acmeBlock, 60.6),
            due(acmeBlock, 960),
        ]
        for other in changed {
            #expect(DueBlockAlert.isChange(from: [acme], to: [other], at: second(10)))
        }
        // 59.6 and 60.4 round to the same second, which is all a notification keeps.
        let planned = DateInterval(start: second(60), duration: 3600)
        #expect(!DueBlockAlert.isChange(
            from: [due(acmeBlock, 59.6, planned: planned)], to: [due(acmeBlock, 60.4, planned: planned)],
            at: second(10),
        ))
    }
}

struct DueAlertReplacementTests {
    /// In the first tenth of its second, where the race of card #76 happens.
    private let acme = due(acmeBlock, 60.05)
    private let globex = due(globexBlock, 1800, workspace: "Globex")
    /// Globex moved later, so only the way to the screen decides what is spared.
    private let globexLater = due(globexBlock, 2700, workspace: "Globex")

    @Test(arguments: [60.0, 60.05, 60.5, 61.049])
    func `a block's notification is spared from the start of its second until a second after its moment`(
        now: TimeInterval,
    ) {
        let (pending, spared) = DueBlockAlert.replacing([acme, globex], with: [globexLater], at: second(now))
        #expect(spared == [acmeBlock])
        #expect(pending == [acme, globexLater])
    }

    @Test(arguments: [59.999, 61.05, 120])
    func `a block's notification before its second, or a second after its moment, is not spared`(now: TimeInterval) {
        let (pending, spared) = DueBlockAlert.replacing([acme, globex], with: [globexLater], at: second(now))
        #expect(spared.isEmpty)
        #expect(pending == [globexLater])
    }

    @Test func `one request per block: two blocks announced in the same second are each spared on their way`() {
        let both = [acme, due(globexBlock, 60.05, workspace: "Globex")]
        let (pending, spared) = DueBlockAlert.replacing(both, with: [], at: second(60.06))
        #expect(spared == [acmeBlock, globexBlock])
        #expect(pending == both)
    }

    @Test func `a spared notification is carried to the next replacement and dropped once it is shown`() {
        let first = DueBlockAlert.replacing([acme, globex], with: [globexLater], at: second(60.06))
        #expect(first.spared == [acmeBlock])

        let carried = DueBlockAlert.replacing(first.pending, with: [globex], at: second(60.9))
        #expect(carried.spared == [acmeBlock])
        #expect(carried.pending == [acme, globex])

        let shown = DueBlockAlert.replacing(carried.pending, with: [globexLater], at: second(61.2))
        #expect(shown.spared.isEmpty)
        #expect(shown.pending == [globexLater])
    }

    @Test func `a plan that moves a block on its way replaces it, so it is not kept twice`() {
        let moved = due(acmeBlock, 960)
        let (pending, spared) = DueBlockAlert.replacing([acme, globex], with: [moved], at: second(60.06))
        #expect(spared == [acmeBlock])
        #expect(pending == [moved])
    }

    @Test func `a block the plan keeps in the same whole second is spared, whatever its text`() {
        let kept = [due(acmeBlock, 60.7), due(acmeBlock, 60.05, workspace: "Globex")]
        for other in kept {
            let (pending, spared) = DueBlockAlert.replacing([acme, globex], with: [other], at: second(30))
            #expect(spared == [acmeBlock])
            #expect(pending == [other])
        }
    }

    @Test func `a block the plan moves to another whole second, or leaves out, is not spared before its second`() {
        for plan in [[due(acmeBlock, 61.05)], [due(acmeBlock, 59.95)], [globex], []] {
            let (pending, spared) = DueBlockAlert.replacing([acme], with: plan, at: second(30))
            #expect(spared.isEmpty)
            #expect(pending == plan)
        }
    }

    @Test func `with the clock moved back a carried notification is neither spared nor kept`() {
        let first = DueBlockAlert.replacing([acme, globex], with: [globexLater], at: second(60.06))
        let (pending, spared) = DueBlockAlert.replacing(first.pending, with: [globex], at: second(30))
        #expect(spared.isEmpty)
        #expect(pending == [globex])
    }
}

// MARK: - The timer's alerts through the shared helpers

@Test func `the timer's alerts still go by kind through the helpers they share with the planned blocks'`() {
    // The timer spares by kind, a kept kind too, and the plan by block, in the same second.
    let warning = PlannedAlert(kind: .warning, date: second(60.05), workspace: "Acme")
    let blockEnd = PlannedAlert(kind: .blockEnd, date: second(3600), workspace: "Acme")
    let timer = PlannedAlert.replacing([warning, blockEnd], with: [blockEnd], at: second(60.06))
    let plan = DueBlockAlert.replacing([acmeAnnouncement], with: [], at: second(60.06))

    #expect(timer.spared == [.warning, .blockEnd])
    #expect(timer.pending == [warning, blockEnd])
    #expect(plan.spared == [acmeBlock])
    #expect(!PlannedAlert.isChange(from: [warning, blockEnd], to: [blockEnd], at: second(60.06)))
}

/// Acme's announcement in the same second as the warning above.
private let acmeAnnouncement = due(acmeBlock, 60.05)

// MARK: - One sound a tick

@Test func `of the moments passed since the last settle, the timer's sound plays before a planned block's`() {
    let standard = AlertSettings.standard
    #expect(standard.sound(among: [.blockEnd, .plannedBlockDue]) == .blockEnd)
    #expect(standard.sound(among: [.focusEnd, .plannedBlockDue]) == .focusEnd)
    #expect(standard.sound(among: [nil, .plannedBlockDue]) == .plannedBlockDue)
    #expect(standard.sound(among: [.breakEnd, nil]) == .breakEnd)
    #expect(standard.sound(among: [nil, nil]) == nil)
    #expect(standard.sound(among: []) == nil)
}

@Test func `a sound switched off gives way to the next one, and with every sound off none plays`() {
    let planOnly = AlertSettings(notifications: [], sounds: [.plannedBlockDue])
    #expect(planOnly.sound(among: [.blockEnd, .plannedBlockDue]) == .plannedBlockDue)
    // The warning's sound is off by default, so the planned block's plays.
    #expect(AlertSettings.standard.sound(among: [.warning, .plannedBlockDue]) == .plannedBlockDue)
    let timerOnly = AlertSettings(notifications: [.plannedBlockDue], sounds: [.blockEnd])
    #expect(timerOnly.sound(among: [nil, .plannedBlockDue]) == nil)
    #expect(AlertSettings(notifications: [], sounds: []).sound(among: [.blockEnd, .plannedBlockDue]) == nil)
}
