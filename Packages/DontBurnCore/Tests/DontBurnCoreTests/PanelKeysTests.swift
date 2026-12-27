@testable import DontBurnCore
import Testing

// Card #152: the compact panel's own keys on the question before a start,
// on the plan, on the forms, and Escape. Each expected intent is what the
// panel's handlers on main did with the key before the rules moved into
// `PanelKeys`: `passOn` where they returned false, `nothing` where they
// returned true and did nothing, and the form's own keys where they handed
// the key to "Break for" or the custom block form.

// MARK: - The key

@Test func `a key types the same without its modifiers unless told otherwise, and knows Return, Enter and Escape`() {
    let key = PressedKey(keyCode: 45, characters: "n", modifiers: .command)
    #expect(key.charactersIgnoringModifiers == "n")
    #expect(!key.isRepeat)
    let shifted = PressedKey(keyCode: 18, characters: "!", charactersIgnoringModifiers: "1")
    #expect(shifted.charactersIgnoringModifiers == "1")
    #expect([36, 76].allSatisfy { PressedKey(keyCode: $0).isReturn })
    #expect(PressedKey(keyCode: 53).isEscape)
    #expect(![35, 52, 53, 77].contains { PressedKey(keyCode: $0).isReturn })
    #expect(![36, 52, 54].contains { PressedKey(keyCode: $0).isEscape })
}

// MARK: - The question before a start

@Test(arguments: [nil, .working] as [TimerState?], [[], .shift] as [ShortcutModifiers])
func `on the question before a start Return or Enter starts anyway and Escape goes back, with or without shift`(
    state: TimerState?, modifiers: ShortcutModifiers,
) {
    let keys = PanelKeys(page: .confirmStart, timerState: state, workspaceCount: 3, offersPlan: true)

    #expect(keys.intent(of: .returnKey(modifiers)) == .startAnyway)
    #expect(keys.intent(of: .returnKey(modifiers, keypad: true)) == .startAnyway)
    #expect(keys.intent(of: .escape(modifiers)) == .cancelStart)
}

@Test(arguments: ["1", "2", "9", "0", "b", "B", "p", "e", "s", "+", "x", "\t"])
func `on the question before a start any other key without command, control or option does nothing`(text: String) {
    #expect(PanelKeys.idle(.confirmStart).intent(of: .typed(text)) == .nothing)
    #expect(PanelKeys.running(.working, .confirmStart).intent(of: .typed(text)) == .nothing)
    #expect(PanelKeys.idle(.confirmStart).intent(of: .downArrow) == .nothing)
}

@Test func `on the question before a start a held key does nothing, Return and Escape too`() {
    let keys = PanelKeys.idle(.confirmStart)

    #expect(keys.intent(of: .returnKey(repeat: true)) == .nothing)
    #expect(keys.intent(of: .returnKey(repeat: true, keypad: true)) == .nothing)
    #expect(keys.intent(of: .escape(repeat: true)) == .nothing)
    #expect(keys.intent(of: .typed("1", repeat: true)) == .nothing)
}

@Test func `on the question before a start a key with command, control or option is the panel's own`() {
    let keys = PanelKeys.idle(.confirmStart)

    for modifiers in [ShortcutModifiers.command, .option, .control, [.command, .shift]] {
        #expect(keys.intent(of: .returnKey(modifiers)) == .passOn, "\(modifiers)")
        #expect(keys.intent(of: .escape(modifiers)) == .closePanel, "\(modifiers)")
    }
    #expect(keys.intent(of: .typed("n", .command)) == .openCustomBlock(anyway: false))
    #expect(keys.intent(of: .typed("o", .command)) == .openWindow)
    #expect(keys.intent(of: .typed("1", .option)) == .passOn)
}

// MARK: - Return on the plan

@Test(arguments: [nil, .working, .onBreak] as [TimerState?])
func `on the main page Return or Enter starts the plan the page offers, with or without shift, once while held`(
    state: TimerState?,
) {
    let keys = PanelKeys(timerState: state, workspaceCount: 3, offersPlan: true)

    #expect(keys.intent(of: .returnKey()) == .startPlanned)
    #expect(keys.intent(of: .returnKey(keypad: true)) == .startPlanned)
    #expect(keys.intent(of: .returnKey(.shift)) == .startPlanned)
    #expect(keys.intent(of: .returnKey(repeat: true)) == .nothing)
    #expect(keys.intent(of: .returnKey(repeat: true, keypad: true)) == .nothing)
}

@Test(arguments: PanelKeys.timerStates)
func `on the main page Return passes on without an offer, or with command, control or option`(state: TimerState?) {
    let plain = PanelKeys(timerState: state, workspaceCount: 3)
    let offered = PanelKeys(timerState: state, workspaceCount: 3, offersPlan: true)

    #expect(plain.intent(of: .returnKey()) == .passOn)
    #expect(plain.intent(of: .returnKey(repeat: true)) == .passOn)
    for modifiers in [ShortcutModifiers.command, .option, .control, [.option, .shift]] {
        #expect(offered.intent(of: .returnKey(modifiers)) == .passOn, "\(modifiers)")
    }
}

@Test func `the Return key starts no plan on a page other than the main one`() {
    func keys(_ page: PanelPage, _ state: TimerState? = nil) -> PanelKeys {
        PanelKeys(page: page, timerState: state, workspaceCount: 3, offersPlan: true)
    }

    #expect(keys(.switching, .working).intent(of: .returnKey()) == .passOn)
    #expect(keys(.issue).intent(of: .returnKey()) == .passOn)
    #expect(keys(.customBlock).intent(of: .returnKey()) == .customBlockKey)
    #expect(keys(.breakLength).intent(of: .returnKey()) == .breakLengthKey)
}

// MARK: - The forms

/// Keys without ⌘, ⌃ or ⌥ that a form could take.
private let formKeys = ["b", "1", "4", "5", "p", "e", "s", "+", "x", "\t"].map { PressedKey.typed($0) }
    + [.returnKey(), .returnKey(keypad: true), .escape(), .downArrow]

@Test(arguments: [nil, .working] as [TimerState?])
func `on Break for every key without command, control or option is the page's, held or not`(state: TimerState?) {
    let keys = PanelKeys(page: .breakLength, timerState: state, workspaceCount: 3, offersPlan: true)

    for key in formKeys {
        #expect(keys.intent(of: key) == .breakLengthKey, "\(key)")
        #expect(keys.intent(of: key.held) == .breakLengthKey, "held \(key)")
        #expect(keys.intent(of: key.shifted) == .breakLengthKey, "shifted \(key)")
    }
}

@Test func `on Break for command N passes on, while command O, command E and Escape with a modifier still act`() {
    let keys = PanelKeys.idle(.breakLength)

    #expect(keys.intent(of: .typed("n", .command)) == .passOn)
    #expect(keys.intent(of: .typed("o", .command)) == .openWindow)
    #expect(keys.intent(of: .typed("e", .command)) == .toggleExpanded)
    #expect(keys.intent(of: .escape(.command)) == .closePanel)
    #expect(keys.intent(of: .escape(.option)) == .closePanel)
    #expect(keys.intent(of: .typed("b", .control)) == .passOn)
    #expect(keys.intent(of: .typed("1", .option)) == .passOn)
}

@Test func `with nothing running every key without command, control or option is the custom block form's`() {
    let keys = PanelKeys(page: .customBlock, workspaceCount: 3, offersPlan: true)

    for key in formKeys {
        #expect(keys.intent(of: key) == .customBlockKey, "\(key)")
        #expect(keys.intent(of: key.held) == .customBlockKey, "held \(key)")
        #expect(keys.intent(of: key.shifted) == .customBlockKey, "shifted \(key)")
    }
}

@Test func `on the custom block form Escape with a modifier goes back to the main page, and command N passes on`() {
    let keys = PanelKeys.idle(.customBlock)

    for modifiers in [ShortcutModifiers.command, .option, .control, .all] {
        #expect(keys.intent(of: .escape(modifiers)) == .show(.main), "\(modifiers)")
        #expect(keys.intent(of: .escape(modifiers, repeat: true)) == .show(.main), "\(modifiers)")
    }
    #expect(keys.intent(of: .typed("n", .command)) == .passOn)
    #expect(keys.intent(of: .typed("o", .command)) == .openWindow)
}

@Test func `on the custom block form while a block runs Escape goes back, held too, and the quick actions act`() {
    let keys = PanelKeys.running(.working, .customBlock)

    #expect(keys.intent(of: .escape()) == .show(.main))
    #expect(keys.intent(of: .escape(repeat: true)) == .show(.main))
    #expect(keys.intent(of: .typed("p")) == .perform(.pauseOrResume))
    #expect(keys.intent(of: .typed("b")) == .takeBreak)
    #expect(keys.intent(of: .typed("e")) == .endBlock)
    #expect(keys.intent(of: .typed("1")) == .passOn)
    #expect(keys.intent(of: .returnKey()) == .passOn)
}

// MARK: - Escape

@Test(arguments: [PanelPage.main, .switching, .issue, .issueStep])
func `the Escape key closes the panel on every other page, with any modifier and when held`(page: PanelPage) {
    for state in PanelKeys.timerStates {
        let keys = PanelKeys(page: page, timerState: state, workspaceCount: 3, offersPlan: true)
        for modifiers in PanelKeys.everyModifier {
            #expect(keys.intent(of: .escape(modifiers)) == .closePanel, "\(String(describing: state)) \(modifiers)")
            #expect(keys.intent(of: .escape(modifiers, repeat: true)) == .closePanel)
        }
    }
}

@Test func `the Escape key with a modifier closes the panel on Break for and on the question before a start`() {
    for page in [PanelPage.breakLength, .confirmStart] {
        for modifiers in PanelKeys.everyModifier where !modifiers.isDisjoint(with: [.command, .control, .option]) {
            #expect(PanelKeys.idle(page).intent(of: .escape(modifiers)) == .closePanel, "\(page) \(modifiers)")
        }
    }
}
