@testable import DontBurnCore

// Card #152: keys as the panels' handlers on main read them, and the compact
// panel in the states its keys were tested in.

extension PressedKey {
    /// The virtual key codes of the keys the tests press, by what they type.
    private static let codes: [String: Int] = [
        "a": 0, "b": 11, "p": 35, "e": 14, "s": 1, "n": 45, "o": 31, "x": 7, "q": 12, "w": 13, "+": 24, "\t": 48,
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25,
    ]

    /// ↑, which types the arrow's own character.
    static let upArrow = PressedKey(keyCode: 126, characters: "\u{F700}")
    /// ↓, which types the arrow's own character.
    static let downArrow = PressedKey(keyCode: 125, characters: "\u{F701}")

    /// The key that types `text`, held with `modifiers`, as a repeat when `isRepeat`.
    static func typed(_ text: String, _ modifiers: ShortcutModifiers = [], repeat isRepeat: Bool = false) -> Self {
        Self(keyCode: codes[text.lowercased()] ?? 0, characters: text, modifiers: modifiers, isRepeat: isRepeat)
    }

    /// Return, or the keypad's Enter when `keypad`.
    static func returnKey(
        _ modifiers: ShortcutModifiers = [], repeat isRepeat: Bool = false, keypad: Bool = false,
    ) -> Self {
        Self(keyCode: keypad ? 76 : 36, characters: keypad ? "\u{3}" : "\r", modifiers: modifiers, isRepeat: isRepeat)
    }

    static func escape(_ modifiers: ShortcutModifiers = [], repeat isRepeat: Bool = false) -> Self {
        Self(keyCode: 53, characters: "\u{1B}", modifiers: modifiers, isRepeat: isRepeat)
    }

    /// The same key, held down.
    var held: Self {
        Self(keyCode: keyCode, characters: characters, modifiers: modifiers, isRepeat: true)
    }

    /// The same key with ⇧ added.
    var shifted: Self {
        Self(keyCode: keyCode, characters: characters, modifiers: modifiers.union(.shift), isRepeat: isRepeat)
    }
}

extension PanelKeys {
    /// Every page the panel shows.
    static let pages: [PanelPage] = [
        .main, .switching, .customBlock, .breakLength, .issue, .issueStep, .confirmStart,
    ]

    /// Every state of the timer, `nil` while nothing runs.
    static let timerStates: [TimerState?] = [nil] + TimerState.allCases

    /// Every combination of ⌃, ⌥, ⇧ and ⌘, none included.
    static let everyModifier: [ShortcutModifiers] = (0 ... 15).map { ShortcutModifiers(rawValue: $0) }

    /// The panel on `page` with nothing running, a store and `workspaces` workspaces.
    static func idle(_ page: PanelPage = .main, workspaces: Int = 3) -> Self {
        Self(page: page, workspaceCount: workspaces)
    }

    /// The panel on `page` while the timer is in `state`.
    static func running(_ state: TimerState = .working, _ page: PanelPage = .main, workspaces: Int = 3) -> Self {
        Self(page: page, timerState: state, workspaceCount: workspaces)
    }
}
