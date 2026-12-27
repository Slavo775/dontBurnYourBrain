@testable import DontBurnCore
import Testing

// Card #152: the compact panel's ⌘ keys, and its keys with nothing running
// and while a block or a break runs. Each expected intent is what the
// panel's handlers on main did with the key, as in `PanelKeysTests`.

// MARK: - Command N, O and E

@Test(arguments: [PanelPage.main, .switching, .confirmStart], [false, true])
func `command N opens the custom block form with nothing running, as Start a block anyway on a quiet day off`(
    page: PanelPage, isDayOffQuiet: Bool,
) {
    let keys = PanelKeys(page: page, workspaceCount: 1, isDayOffQuiet: isDayOffQuiet)

    #expect(keys.intent(of: .typed("n", .command)) == .openCustomBlock(anyway: isDayOffQuiet))
    #expect(keys.intent(of: .typed("N", [.command, .shift])) == .openCustomBlock(anyway: isDayOffQuiet))
    #expect(keys.intent(of: .typed("n", .command, repeat: true)) == .nothing)
}

@Test func `command N passes on on the form, Break for and the picker, while anything runs, or with no workspace`() {
    for page in [PanelPage.customBlock, .breakLength, .issue, .issueStep] {
        #expect(PanelKeys.idle(page).intent(of: .typed("n", .command)) == .passOn, "\(page)")
        #expect(PanelKeys.idle(page).intent(of: .typed("n", .command, repeat: true)) == .passOn, "\(page)")
    }
    for state in TimerState.allCases {
        #expect(PanelKeys.running(state).intent(of: .typed("n", .command)) == .passOn, "\(state)")
    }
    #expect(PanelKeys.idle(workspaces: 0).intent(of: .typed("n", .command)) == .passOn)
    #expect(PanelKeys.idle().intent(of: .typed("n", [.command, .option])) == .passOn)
    #expect(PanelKeys.idle().intent(of: .typed("n", .control)) == .passOn)
}

@Test(arguments: PanelKeys.pages)
func `command O opens the window on every page in every state, with shift too, once while held`(page: PanelPage) {
    for state in PanelKeys.timerStates {
        let keys = PanelKeys(page: page, timerState: state, workspaceCount: 3)
        #expect(keys.intent(of: .typed("o", .command)) == .openWindow, "\(String(describing: state))")
        #expect(keys.intent(of: .typed("O", [.command, .shift])) == .openWindow)
        #expect(keys.intent(of: .typed("o", .command, repeat: true)) == .nothing)
        #expect(keys.intent(of: .typed("o", [.command, .option])) == .passOn)
    }
}

@Test(arguments: PanelKeys.pages, [false, true])
func `command E widens and collapses the panel on every page, but not with shift, once while held`(
    page: PanelPage, isExpanded: Bool,
) {
    for state in PanelKeys.timerStates {
        let keys = PanelKeys(page: page, timerState: state, workspaceCount: 3, isExpanded: isExpanded)
        #expect(keys.intent(of: .typed("e", .command)) == .toggleExpanded, "\(String(describing: state))")
        #expect(keys.intent(of: .typed("e", .command, repeat: true)) == .nothing)
        #expect(keys.intent(of: .typed("E", [.command, .shift])) == .passOn)
        #expect(keys.intent(of: .typed("e", [.command, .control])) == .passOn)
    }
}

// MARK: - Command 1 to 9

@Test(arguments: 1 ... 9)
func `in the wide panel command 1 to 9 focus the session at that place, on every page, once while held`(number: Int) {
    for page in PanelKeys.pages {
        let keys = PanelKeys(page: page, workspaceCount: 3, isExpanded: true)
        #expect(keys.intent(of: .typed("\(number)", .command)) == .focusSession(key: number), "\(page)")
        #expect(keys.intent(of: .typed("\(number)", .command, repeat: true)) == .nothing, "\(page)")
    }
    #expect(PanelKeys.running().intent(of: .typed("\(number)", .command)) == .passOn)
}

@Test func `command digits focus nothing in the narrow panel, nor command 0, nor with shift, control or option`() {
    let wide = PanelKeys(workspaceCount: 3, isExpanded: true)
    let shifted = PressedKey(
        keyCode: 18, characters: "!", charactersIgnoringModifiers: "1", modifiers: [.command, .shift],
    )

    #expect(PanelKeys.idle().intent(of: .typed("1", .command)) == .passOn)
    #expect(PanelKeys.idle().intent(of: .typed("1", .command, repeat: true)) == .passOn)
    #expect(wide.intent(of: .typed("0", .command)) == .passOn)
    #expect(wide.intent(of: shifted) == .passOn)
    #expect(wide.intent(of: .typed("1", [.command, .option])) == .passOn)
    #expect(wide.intent(of: .typed("1", [.command, .control])) == .passOn)
    #expect(wide.intent(of: .typed("x", .command)) == .passOn)
    #expect(wide.intent(of: .typed("q", .command)) == .passOn)
}

@Test func `a key with control or option, without command, passes on`() {
    let panels = [
        PanelKeys.idle(), .running(), .running(.working, .switching), PanelKeys(workspaceCount: 3, isExpanded: true),
    ]
    for keys in panels {
        for modifiers in [ShortcutModifiers.control, .option, [.control, .option], [.option, .shift]] {
            for text in ["b", "1", "p", "e", "s", "+", "x"] {
                #expect(keys.intent(of: .typed(text, modifiers)) == .passOn, "\(text) \(modifiers)")
            }
        }
    }
}

// MARK: - Nothing running

@Test func `with nothing running B opens Break for while there is a store, once while held`() {
    #expect(PanelKeys.idle().intent(of: .typed("b")) == .show(.breakLength))
    #expect(PanelKeys.idle().intent(of: .typed("B", .shift)) == .show(.breakLength))
    #expect(PanelKeys.idle(workspaces: 0).intent(of: .typed("b")) == .show(.breakLength))
    #expect(PanelKeys.idle().intent(of: .typed("b", repeat: true)) == .nothing)
    #expect(PanelKeys(hasStore: false, workspaceCount: 3).intent(of: .typed("b")) == .passOn)
    #expect(PanelKeys(hasStore: false).intent(of: .typed("b", repeat: true)) == .passOn)
}

@Test(arguments: 1 ... 9)
func `with nothing running 1 to 9 start the workspace at that place while it is listed, once while held`(number: Int) {
    let keys = PanelKeys.idle(workspaces: 9)

    #expect(keys.intent(of: .typed("\(number)")) == .quickStart(position: number - 1))
    #expect(keys.intent(of: .typed("\(number)", repeat: true)) == .nothing)
    #expect(PanelKeys.idle(workspaces: number).intent(of: .typed("\(number)")) == .quickStart(position: number - 1))
    #expect(PanelKeys.idle(workspaces: number - 1).intent(of: .typed("\(number)")) == .passOn)
}

@Test func `a number on the keypad starts a workspace too, by what it types`() {
    #expect(PanelKeys.idle().intent(of: PressedKey(keyCode: 83, characters: "1")) == .quickStart(position: 0))
    #expect(PanelKeys.idle().intent(of: PressedKey(keyCode: 84, characters: "2")) == .quickStart(position: 1))
}

@Test func `with nothing running a number past the last workspace, 0, or one with no workspace passes on, held too`() {
    #expect(PanelKeys.idle().intent(of: .typed("4")) == .passOn)
    #expect(PanelKeys.idle().intent(of: .typed("4", repeat: true)) == .passOn)
    #expect(PanelKeys.idle().intent(of: .typed("9")) == .passOn)
    #expect(PanelKeys.idle(workspaces: 9).intent(of: .typed("0")) == .passOn)
    #expect(PanelKeys.idle(workspaces: 0).intent(of: .typed("1")) == .passOn)
    #expect(PanelKeys.idle(workspaces: 0).intent(of: .typed("1", repeat: true)) == .passOn)
}

@Test(arguments: ["p", "P", "e", "s", "+", "x", "\t"])
func `with nothing running the quick actions and other keys pass on`(text: String) {
    #expect(PanelKeys.idle().intent(of: .typed(text)) == .passOn)
    #expect(PanelKeys.idle().intent(of: .typed(text, repeat: true)) == .passOn)
}

@Test(arguments: TimerState.allCases)
func `on Switch to the numbers start a workspace and the quick actions pass on`(state: TimerState) {
    let keys = PanelKeys.running(state, .switching)

    #expect(keys.intent(of: .typed("1")) == .quickStart(position: 0))
    #expect(keys.intent(of: .typed("3")) == .quickStart(position: 2))
    #expect(keys.intent(of: .typed("1", repeat: true)) == .nothing)
    #expect(keys.intent(of: .typed("4")) == .passOn)
    for text in ["p", "b", "B", "e", "s", "+"] {
        #expect(keys.intent(of: .typed(text)) == .passOn, "\(text)")
    }
}

// MARK: - While something runs

/// What P, B, +, S and E ask in each state, as main took them.
private let quickActions: [TimerState: [String: PanelKeys.Intent]] = {
    let inBlock: [String: PanelKeys.Intent] = [
        "p": .perform(.pauseOrResume), "b": .takeBreak, "+": .perform(.extend), "s": .show(.switching), "e": .endBlock,
    ]
    return [
        .working: inBlock, .paused: inBlock, .onBreak: inBlock,
        .idleBreak: ["p": .nothing, "b": .takeBreak, "+": .perform(.extend), "s": .show(.switching), "e": .nothing],
        .idle: ["p": .nothing, "b": .takeBreak, "+": .nothing, "s": .show(.switching), "e": .nothing],
    ]
}()

@Test(arguments: TimerState.allCases)
func `while a block or a break runs P, B, plus, S and E act as the state offers, in either case`(
    state: TimerState,
) throws {
    let expected = try #require(quickActions[state])
    let keys = PanelKeys.running(state)

    for (text, intent) in expected {
        #expect(keys.intent(of: .typed(text)) == intent, "\(text)")
        #expect(keys.intent(of: .typed(text.uppercased(), .shift)) == intent, "\(text.uppercased())")
        #expect(keys.intent(of: .typed(text, repeat: true)) == .nothing, "held \(text)")
    }
}

@Test func `while a block runs S does nothing with no workspace to switch to`() {
    #expect(PanelKeys.running(.working, workspaces: 0).intent(of: .typed("s")) == .nothing)
    #expect(PanelKeys.running(.idleBreak, workspaces: 0).intent(of: .typed("s")) == .nothing)
}

@Test(arguments: TimerState.allCases)
func `while a block or a break runs any other key passes on, numbers too`(state: TimerState) {
    let keys = PanelKeys.running(state)

    for text in ["1", "0", "x", "q", "\t", "n", "o"] {
        #expect(keys.intent(of: .typed(text)) == .passOn, "\(text)")
        #expect(keys.intent(of: .typed(text, repeat: true)) == .passOn, "held \(text)")
    }
    #expect(keys.intent(of: .returnKey()) == .passOn)
    #expect(keys.intent(of: .downArrow) == .passOn)
}
