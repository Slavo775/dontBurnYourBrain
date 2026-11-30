@testable import DontBurnCore
import Foundation
import Testing

/// ⌥ Tab and ⌃⇧F12, a shortcut that holds ⇧ itself.
private let optionTab = GlobalShortcut.sessionSwitcher
private let controlShiftF12 = GlobalShortcut(keyCode: 111, modifiers: [.control, .shift])

/// The switcher over the sessions `ids` in `group`, in order, each with
/// Focus unless its id ends in "-no-focus", added one second apart.
private func switcher(_ ids: [String], _ group: SessionGroup = .working) throws -> SessionSwitcher {
    var desk = SessionDesk()
    for (second, id) in ids.enumerated() {
        try desk.add(id, group, at: TimeInterval(second), canFocus: !id.hasSuffix("-no-focus"))
    }
    return SessionSwitcher(list: desk.list(at: 60))
}

/// The ids `switcher` selects, starting with the first, after each of `steps`.
private func selections(_ switcher: SessionSwitcher, _ steps: [SessionSwitcher.Direction]) -> [String?] {
    var switcher = switcher
    var seen = [switcher.selected?.id]
    for direction in steps {
        switcher.step(direction)
        seen.append(switcher.selected?.id)
    }
    return seen
}

// MARK: - The tiles and the first selection

@Test func `the strip lists Needs you, then Working, then Idle with the most recently active first`() throws {
    var desk = SessionDesk()
    try desk.add("old-idle", .idle, at: 0)
    try desk.add("first-working", .working, at: 1)
    try desk.add("new-idle", .idle, at: 2)
    try desk.add("second-working", .working, at: 3)
    try desk.add("waiting", .needsYou, at: 4)
    let switcher = SessionSwitcher(list: desk.list(at: 60))

    #expect(switcher.rows.map(\.id) == ["waiting", "first-working", "second-working", "new-idle", "old-idle"])
    #expect(switcher.rows.map(\.group) == [.needsYou, .working, .working, .idle, .idle])
    #expect(switcher.selected?.id == "waiting")
    #expect(switcher.selection == 0)
}

@Test func `the strip shows the rows of the list it is given, with or without Focus`() throws {
    var desk = SessionDesk()
    try desk.add("waiting-no-focus", .needsYou, at: 0, canFocus: false)
    try desk.add("working", .working, at: 1)
    let list = desk.list(at: 60)

    #expect(SessionSwitcher(list: list).rows == list.rows)
}

@Test func `the first session with Focus is selected, even after a waiting one without Focus`() throws {
    var desk = SessionDesk()
    try desk.add("waiting-no-focus", .needsYou, at: 0, canFocus: false)
    try desk.add("working-no-focus", .working, at: 1, canFocus: false)
    try desk.add("idle", .idle, at: 2)
    let switcher = SessionSwitcher(list: desk.list(at: 60))

    #expect(switcher.rows.map(\.id) == ["waiting-no-focus", "working-no-focus", "idle"])
    #expect(switcher.selection == 2)
    #expect(switcher.selected?.id == "idle")
}

@Test func `with no session there is no tile and no selection, and stepping keeps it so`() throws {
    let switcher = try switcher([])

    #expect(switcher.rows.isEmpty)
    #expect(selections(switcher, [.forward, .backward, .backward]) == [nil, nil, nil, nil])
}

@Test func `with no session that has Focus every tile shows, none is selected, and stepping keeps it so`() throws {
    let switcher = try switcher(["a-no-focus", "b-no-focus"])

    #expect(switcher.rows.map(\.id) == ["a-no-focus", "b-no-focus"])
    #expect(switcher.selection == nil)
    #expect(selections(switcher, [.forward, .backward, .forward]) == [nil, nil, nil, nil])
}

@Test func `a terminal whose Automation was denied gives its sessions no selection, though they show`() throws {
    var desk = SessionDesk()
    try desk.add("web", .needsYou, at: 0)
    let switcher = SessionSwitcher(list: desk.list(at: 60, automationDenied: [.iTerm2]))

    #expect(switcher.rows.map(\.id) == ["web"])
    #expect(switcher.selected == nil)
}

// MARK: - Stepping

@Test func `stepping forward skips sessions without Focus and wraps around to the first`() throws {
    let switcher = try switcher(["a", "b-no-focus", "c", "d", "e-no-focus"])

    #expect(selections(switcher, [.forward, .forward, .forward, .forward]) == ["a", "c", "d", "a", "c"])
}

@Test func `stepping backward skips sessions without Focus and wraps around to the last`() throws {
    let switcher = try switcher(["a-no-focus", "b", "c-no-focus", "d", "e"])

    #expect(selections(switcher, [.backward, .backward, .backward, .backward]) == ["b", "e", "d", "b", "e"])
}

@Test func `a step back undoes a step forward`() throws {
    let switcher = try switcher(["a", "b", "c"])

    #expect(selections(switcher, [.forward, .forward, .backward, .backward, .backward]) == [
        "a", "b", "c", "b", "a", "c",
    ])
}

@Test func `a single session with Focus stays selected whichever way the strip steps`() throws {
    let switcher = try switcher(["a-no-focus", "b", "c-no-focus"])

    #expect(selections(switcher, [.forward, .backward, .backward, .forward]) == ["b", "b", "b", "b", "b"])
}

@Test func `stepping changes only the selection, never the tiles`() throws {
    var switcher = try switcher(["a", "b-no-focus", "c"])
    let rows = switcher.rows
    switcher.step(.forward)
    switcher.step(.backward)
    switcher.step(.backward)

    #expect(switcher.rows == rows)
}

// MARK: - Which way a key steps

@Test func `the shortcut's own keys step forward, and with shift added they step back`() {
    #expect(SessionSwitcher.direction(ofKey: 48, modifiers: .option, for: optionTab) == .forward)
    #expect(SessionSwitcher.direction(ofKey: 48, modifiers: [.option, .shift], for: optionTab) == .backward)
}

@Test(arguments: [
    (48, []), (48, .shift), (48, [.option, .command]), (48, [.option, .control]), (48, [.option, .shift, .command]),
    (49, .option), (49, [.option, .shift]), (53, []), (53, .option),
] as [(Int, ShortcutModifiers)])
func `another key, or the shortcut's key with other modifiers, does not step`(
    keyCode: Int, modifiers: ShortcutModifiers,
) {
    #expect(SessionSwitcher.direction(ofKey: keyCode, modifiers: modifiers, for: optionTab) == nil)
}

@Test(arguments: [
    (111, .control), (111, [.control, .option, .shift]), (111, [.control, .shift, .command]), (48, [.control, .shift]),
] as [(Int, ShortcutModifiers)])
func `a shortcut that holds shift itself steps forward on its own keys, and no key steps it back`(
    keyCode: Int, modifiers: ShortcutModifiers,
) throws {
    let shortcut = try #require(controlShiftF12)

    #expect(SessionSwitcher.direction(ofKey: 111, modifiers: [.control, .shift], for: shortcut) == .forward)
    #expect(SessionSwitcher.direction(ofKey: keyCode, modifiers: modifiers, for: shortcut) == nil)
}

@Test func `a changed shortcut steps with its own keys and no longer with option Tab`() throws {
    let controlOptionCommand: ShortcutModifiers = [.control, .option, .command]
    let shortcut = try #require(GlobalShortcut(keyCode: 111, modifiers: controlOptionCommand))

    #expect(SessionSwitcher.direction(ofKey: 111, modifiers: controlOptionCommand, for: shortcut) == .forward)
    #expect(SessionSwitcher.direction(ofKey: 111, modifiers: .all, for: shortcut) == .backward)
    #expect(SessionSwitcher.direction(ofKey: 48, modifiers: .option, for: shortcut) == nil)
}

// MARK: - When the shortcut is let go

@Test(arguments: [
    (ShortcutModifiers(), true), (.shift, true), (.command, true), (.control, true), ([.command, .shift], true),
    (.option, false), ([.option, .command], false), ([.option, .shift], false), (.all, false),
] as [(ShortcutModifiers, Bool)])
func `option Tab is let go once option is up, whatever else is held`(held: ShortcutModifiers, isReleased: Bool) {
    #expect(optionTab.isReleased(holding: held) == isReleased)
}

@Test(arguments: [
    (ShortcutModifiers(), true), (.option, true), (.command, true), ([.option, .command], true),
    (.shift, false), (.control, false), ([.control, .shift], false), (.all, false),
] as [(ShortcutModifiers, Bool)])
func `control shift F12 is not let go while control or shift is held`(
    held: ShortcutModifiers, isReleased: Bool,
) throws {
    let shortcut = try #require(controlShiftF12)

    #expect(shortcut.isReleased(holding: held) == isReleased)
}
