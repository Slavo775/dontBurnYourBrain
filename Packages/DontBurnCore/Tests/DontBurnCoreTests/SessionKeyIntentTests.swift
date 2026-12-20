@testable import DontBurnCore
import Foundation
import Testing

// Card #152: ⌥⌘1 to ⌥⌘9 in the sessions' column, and the keys of the open
// session switcher's strip. Each expected outcome is what
// `SessionColumn.handleIssueKey(_:)` and `SessionSwitcherController.handleKey(_:)`
// did on main: `nil` where the column left the key to the open picker,
// `nothing` where it took the key and did nothing.

/// The digit keys 1 to 9 of an ANSI keyboard, by virtual key code.
private let digitKeyCodes = [18, 19, 20, 21, 23, 22, 26, 28, 25]

/// The key on `keyCode` with ⌥⌘ and `added`, typing what ⌥ makes of it.
private func optionCommand(
    _ keyCode: Int, _ added: ShortcutModifiers = [], repeat isRepeat: Bool = false,
) -> PressedKey {
    PressedKey(keyCode: keyCode, characters: "¡", modifiers: added.union([.option, .command]), isRepeat: isRepeat)
}

private func desk(working count: Int) throws -> SessionDesk {
    var desk = SessionDesk()
    for number in stride(from: 1, through: count, by: 1) {
        try desk.add("s\(number)", .working, at: TimeInterval(number))
    }
    return desk
}

// MARK: - Option command 1 to 9

@Test func `option command 1 to 9 open the picker of the session at that place, by key code`() throws {
    let list = try desk(working: 11).list(at: 60)

    for (place, keyCode) in digitKeyCodes.enumerated() {
        #expect(list.issueKeyIntent(of: optionCommand(keyCode)) == .openPicker("s\(place + 1)"), "\(keyCode)")
    }
}

@Test func `a session without Focus has its picker opened too`() throws {
    var desk = SessionDesk()
    try desk.add("waiting-no-focus", .needsYou, at: 0, canFocus: false)
    try desk.add("working", .working, at: 1)
    let list = desk.list(at: 60)

    #expect(list.issueKeyIntent(of: optionCommand(18)) == .openPicker("waiting-no-focus"))
    #expect(list.issueKeyIntent(of: optionCommand(19)) == .openPicker("working"))
}

@Test func `a place past the last row, an empty list or a held key is the column's but opens nothing`() throws {
    let three = try desk(working: 3).list(at: 60)

    for keyCode in digitKeyCodes.dropFirst(3) {
        #expect(three.issueKeyIntent(of: optionCommand(keyCode)) == .nothing, "\(keyCode)")
    }
    for keyCode in digitKeyCodes {
        #expect(SessionDesk().list(at: 0).issueKeyIntent(of: optionCommand(keyCode)) == .nothing, "\(keyCode)")
        #expect(three.issueKeyIntent(of: optionCommand(keyCode, repeat: true)) == .nothing, "held \(keyCode)")
    }
}

@Test func `option command keys follow the chosen chip`() throws {
    var desk = SessionDesk()
    try desk.add("web", .needsYou, at: 0)
    try desk.add("data", .working, at: 1, in: "/code/globex-data")
    let globex = desk.list(at: 60, filter: .workspace(desk.globex.id))

    #expect(globex.issueKeyIntent(of: optionCommand(18)) == .openPicker("data"))
    #expect(globex.issueKeyIntent(of: optionCommand(19)) == .nothing)
}

@Test(arguments: [
    [.option, .command, .shift], [.option, .command, .control], .all, .command, .option, [.command, .shift], [],
] as [ShortcutModifiers])
func `a digit without exactly option and command is not an issue key`(modifiers: ShortcutModifiers) throws {
    let list = try desk(working: 3).list(at: 60)

    for keyCode in digitKeyCodes {
        let key = PressedKey(keyCode: keyCode, characters: "1", modifiers: modifiers)
        #expect(list.issueKeyIntent(of: key) == nil, "\(keyCode)")
    }
}

@Test(arguments: [29, 82, 83, 0, 53, 36, 125])
func `option command on a key other than 1 to 9 is not an issue key, the keypad's digits included`(
    keyCode: Int,
) throws {
    #expect(try desk(working: 3).list(at: 60).issueKeyIntent(of: optionCommand(keyCode)) == nil)
    #expect(SessionDesk().list(at: 0).issueKeyIntent(of: optionCommand(keyCode, repeat: true)) == nil)
}

// MARK: - The switcher's strip

private let optionTab = GlobalShortcut.sessionSwitcher

/// The strip's shortcuts: ⌥ Tab, ⌥ Escape and ⌃⇧F12.
private let switcherShortcuts = [
    optionTab,
    GlobalShortcut(keyCode: 53, modifiers: .option),
    GlobalShortcut(keyCode: 111, modifiers: [.control, .shift]),
].compactMap(\.self)

@Test func `the Escape key closes the strip with any modifier, held or not, even when the shortcut is on Escape`() {
    #expect(switcherShortcuts.count == 3)
    for shortcut in switcherShortcuts {
        for modifiers in PanelKeys.everyModifier {
            for isRepeat in [false, true] {
                let key = PressedKey.escape(modifiers, repeat: isRepeat)
                #expect(SessionSwitcher.intent(of: key, for: shortcut) == .close, "\(shortcut) \(modifiers)")
            }
        }
    }
}

@Test func `the shortcut's keys step forward and with shift added back, on each repeat too`() {
    for isRepeat in [false, true] {
        let forward = PressedKey(keyCode: 48, characters: "\t", modifiers: .option, isRepeat: isRepeat)
        let backward = PressedKey(keyCode: 48, characters: "\t", modifiers: [.option, .shift], isRepeat: isRepeat)
        #expect(SessionSwitcher.intent(of: forward, for: optionTab) == .step(.forward))
        #expect(SessionSwitcher.intent(of: backward, for: optionTab) == .step(.backward))
    }
}

@Test func `a shortcut that holds shift steps forward on its keys, and nothing steps it back`() throws {
    let shortcut = try #require(GlobalShortcut(keyCode: 111, modifiers: [.control, .shift]))

    #expect(SessionSwitcher.intent(of: PressedKey(keyCode: 111, modifiers: [.control, .shift]), for: shortcut)
        == .step(.forward))
    #expect(SessionSwitcher.intent(of: PressedKey(keyCode: 111, modifiers: .control), for: shortcut) == .nothing)
}

@Test(arguments: [
    (48, []), (48, .command), (48, [.option, .command]), (12, .command), (0, []), (49, .option), (125, []), (36, []),
] as [(Int, ShortcutModifiers)])
func `any other key does nothing on the strip, command Q too`(keyCode: Int, modifiers: ShortcutModifiers) {
    for isRepeat in [false, true] {
        let key = PressedKey(keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat)
        #expect(SessionSwitcher.intent(of: key, for: optionTab) == .nothing)
    }
}
