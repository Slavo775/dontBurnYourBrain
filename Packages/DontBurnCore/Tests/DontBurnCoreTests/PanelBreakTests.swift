@testable import DontBurnCore
import Testing

// Card #239: what the panel's Break does, on its button and on B. Each
// expected outcome is what `PanelNavigation.takeBreak(with:)` did on main.

@Test(arguments: TimerState.allCases, [5, 15])
func `a due planned break starts at its planned length, whatever the state`(state: TimerState, minutes: Int) {
    #expect(PanelBreak(in: state, dueBreakMinutes: minutes) == .startDue(minutes: minutes))
}

@Test(arguments: [
    (TimerState.idle, PanelBreak.chooseLength),
    (.working, .chooseLength),
    (.paused, .nothing),
    (.onBreak, .endBreak),
    (.idleBreak, .endBreak),
])
func `without a due break, Break opens Break for where one can start, ends a break, and does nothing while paused`(
    state: TimerState, expected: PanelBreak,
) {
    #expect(PanelBreak(in: state, dueBreakMinutes: nil) == expected)
}
