@testable import DontBurnCore
import Foundation
import Testing

// Card #76: when a new plan needs other notifications, and which pending ones
// a replacement leaves alone, because they may be on their way to the screen
// or because the new plan keeps them in the same second.

/// An Acme alert of `kind` whose moment is `seconds` after nine, a whole second.
private func alert(
    _ kind: AlertKind, _ seconds: TimeInterval, workspace: String? = "Acme", breakMinutes: Int? = nil,
    waitsForResume: Bool = false,
) -> PlannedAlert {
    PlannedAlert(
        kind: kind, date: nine.addingTimeInterval(seconds), workspace: workspace, breakMinutes: breakMinutes,
        waitsForResume: waitsForResume,
    )
}

/// The instant `seconds` after nine.
private func second(_ seconds: TimeInterval) -> Date {
    nine.addingTimeInterval(seconds)
}

struct AlertChangeTests {
    private let blockEnd = alert(.blockEnd, 3600)
    private let focusEnd = alert(.focusEnd, 60, breakMinutes: 5)

    @Test func `the same plan asks for no change, an empty one or one alert more does`() {
        #expect(!PlannedAlert.isChange(from: [blockEnd, focusEnd], to: [blockEnd, focusEnd], at: second(10)))
        #expect(PlannedAlert.isChange(from: [blockEnd, focusEnd], to: [], at: second(10)))
        #expect(PlannedAlert.isChange(from: [blockEnd], to: [blockEnd, focusEnd], at: second(10)))
        #expect(!PlannedAlert.isChange(from: [], to: [], at: second(10)))
    }

    @Test(arguments: [60.0, 60.5, 60.999])
    func `an alert whose moment came less than a second ago is left out of the compare`(now: TimeInterval) {
        #expect(!PlannedAlert.isChange(from: [blockEnd, focusEnd], to: [blockEnd], at: second(now)))
    }

    @Test(arguments: [59.999, 61, 120])
    func `an alert whose moment lies ahead, or came a second or more ago, still counts`(now: TimeInterval) {
        #expect(PlannedAlert.isChange(from: [blockEnd, focusEnd], to: [blockEnd], at: second(now)))
    }

    @Test func `a change to the rest of the plan counts while an alert is left out`() {
        let later = alert(.blockEnd, 4500)
        #expect(PlannedAlert.isChange(from: [blockEnd, focusEnd], to: [later], at: second(60.2)))
    }

    @Test func `alerts are compared by their rounded second, which is all a notification keeps`() {
        let early = alert(.focusEnd, 59.6, breakMinutes: 5)
        let late = alert(.focusEnd, 60.4, breakMinutes: 5)
        #expect(!PlannedAlert.isChange(from: [early], to: [late], at: second(10)))
        #expect(PlannedAlert.isChange(from: [late], to: [alert(.focusEnd, 60.6, breakMinutes: 5)], at: second(10)))
    }

    @Test func `the kind and everything the text names make a different notification`() {
        let changed = [
            alert(.warning, 60, breakMinutes: 5),
            alert(.focusEnd, 60, workspace: "Globex", breakMinutes: 5),
            alert(.focusEnd, 60, workspace: nil, breakMinutes: 5),
            alert(.focusEnd, 60, breakMinutes: 15),
            alert(.focusEnd, 60, breakMinutes: 5, waitsForResume: true),
        ]
        for other in changed {
            #expect(PlannedAlert.isChange(from: [focusEnd], to: [other], at: second(10)))
        }
    }
}

struct AlertReplacementTests {
    private let blockEnd = alert(.blockEnd, 3600)
    /// In the first tenth of its second, where the race of card #76 happens.
    private let warning = alert(.warning, 60.05)
    /// The block's end moved to another second, as +15 does, so only the way
    /// to the screen decides what is spared.
    private let later = alert(.blockEnd, 4500)

    @Test(arguments: [60.0, 60.05, 60.5, 61.049])
    func `an alert is spared from the start of its second until a second after its moment`(now: TimeInterval) {
        let (pending, spared) = PlannedAlert.replacing([blockEnd, warning], with: [later], at: second(now))
        #expect(spared == [.warning])
        #expect(pending.count == 2)
        #expect(pending.contains(warning))
        #expect(pending.contains(later))
    }

    @Test(arguments: [59.999, 61.05, 120])
    func `an alert before its second or a second after its moment is not spared`(now: TimeInterval) {
        let (pending, spared) = PlannedAlert.replacing([blockEnd, warning], with: [later], at: second(now))
        #expect(spared.isEmpty)
        #expect(pending == [later])
    }

    @Test func `a spared alert is carried to the next replacement and dropped once it is shown`() {
        let first = PlannedAlert.replacing([blockEnd, warning], with: [later], at: second(60.06))

        let carried = PlannedAlert.replacing(first.pending, with: [blockEnd], at: second(60.9))
        #expect(carried.spared == [.warning])
        #expect(carried.pending.contains(warning))

        let shown = PlannedAlert.replacing(carried.pending, with: [later], at: second(61.2))
        #expect(shown.spared.isEmpty)
        #expect(shown.pending == [later])
    }

    @Test func `a plan that holds a spared kind replaces it, so it is not kept twice`() {
        let moved = alert(.warning, 960)
        let (pending, spared) = PlannedAlert.replacing([blockEnd, warning], with: [moved], at: second(60.06))
        #expect(spared == [.warning])
        #expect(pending == [moved])
    }

    @Test func `every kind on its way is spared, and nothing else is`() {
        let focusEnd = alert(.focusEnd, 60.05, breakMinutes: 1)
        let breakEnd = alert(.breakEnd, 120)
        let (_, spared) = PlannedAlert.replacing([blockEnd, breakEnd, focusEnd, warning], with: [], at: second(60.06))
        #expect(spared == [.focusEnd, .warning])
    }

    @Test func `with the clock moved back a carried alert is neither spared nor kept`() {
        let first = PlannedAlert.replacing([blockEnd, warning], with: [later], at: second(60.06))
        #expect(first.spared == [.warning])

        let (pending, spared) = PlannedAlert.replacing(first.pending, with: [blockEnd], at: second(30))
        #expect(spared.isEmpty)
        #expect(pending == [blockEnd])
    }

    /// Before its second begins, so only the plan keeping it decides.
    @Test(arguments: [30, 1499.98])
    func `a kind the plan keeps in the same whole second is spared, whatever its text`(now: TimeInterval) {
        let focusEnd = alert(.focusEnd, 1500.3, breakMinutes: 5)
        let kept = [
            alert(.focusEnd, 1500.7, breakMinutes: 5),
            alert(.focusEnd, 1500.3, workspace: "Globex", breakMinutes: 5),
            alert(.focusEnd, 1500.3, breakMinutes: 15),
        ]
        for other in kept {
            let (pending, spared) = PlannedAlert.replacing([blockEnd, focusEnd], with: [later, other], at: second(now))
            #expect(spared == [.focusEnd])
            #expect(pending == [later, other])
        }
    }

    /// 60.95 and 61.05 round to the same second, but the trigger keeps them in two.
    @Test(arguments: [60.95, 62, 1501.05])
    func `a kind the plan moves to another whole second is not spared`(seconds: TimeInterval) {
        let focusEnd = alert(.focusEnd, 61.05, breakMinutes: 5)
        let moved = alert(.focusEnd, seconds, breakMinutes: 5)
        let (pending, spared) = PlannedAlert.replacing([focusEnd], with: [moved], at: second(30))
        #expect(spared.isEmpty)
        #expect(pending == [moved])
    }

    @Test func `a kind the plan does not hold is not spared, even with another kind in its second`() {
        let focusEnd = alert(.focusEnd, 1500.3, breakMinutes: 5)
        let sameSecond = alert(.warning, 1500.3)
        let (pending, spared) = PlannedAlert.replacing([focusEnd], with: [sameSecond], at: second(1499.98))
        #expect(spared.isEmpty)
        #expect(pending == [sameSecond])
    }

    @Test func `nothing pending spares nothing and leaves the plan pending`() {
        let (pending, spared) = PlannedAlert.replacing([], with: [blockEnd, warning], at: second(60.06))
        #expect(spared.isEmpty)
        #expect(pending == [blockEnd, warning])
    }
}

// Card #149: at the first replacement after a launch, the timer's requests an
// earlier launch left stand in for the pending plan. Each is read back with its
// kind and its whole second alone, as its trigger keeps it.

/// A request of `kind` that an earlier launch left for `seconds` after nine, as the app reads it back.
private func left(_ kind: AlertKind, _ seconds: TimeInterval) -> PlannedAlert {
    PlannedAlert(kind: kind, date: nine.addingTimeInterval(seconds), workspace: nil)
}

struct LeftRequestTests {
    /// From the start of its second until a second after it, where card #76's rule spares it.
    @Test(arguments: [60.0, 60.5, 60.999])
    func `a left request on its way is spared by an empty plan and stays pending`(now: TimeInterval) {
        let focusEnd = left(.focusEnd, 60)
        let (pending, spared) = PlannedAlert.replacing([focusEnd, left(.blockEnd, 360)], with: [], at: second(now))
        #expect(spared == [.focusEnd])
        #expect(pending == [focusEnd])
    }

    @Test(arguments: [0.0, 59.999, 61])
    func `a left request ahead of its second, or a second past it, is removed by an empty plan`(now: TimeInterval) {
        let (pending, spared) = PlannedAlert.replacing(
            [left(.focusEnd, 60), left(.blockEnd, 360)], with: [], at: second(now),
        )
        #expect(spared.isEmpty)
        #expect(pending.isEmpty)
    }

    @Test func `a left request in the same whole second as the plan's alert of its kind is spared`() {
        let blockEnd = alert(.blockEnd, 3600.4)
        let (pending, spared) = PlannedAlert.replacing(
            [left(.warning, 3300), left(.blockEnd, 3600)], with: [blockEnd], at: second(30),
        )
        #expect(spared == [.blockEnd])
        #expect(pending == [blockEnd])
    }
}
