@testable import DontBurnCore
import Testing

// Card #152: what the shortcut recorder in Settings, Shortcuts does with a
// key. Each expected outcome is what `ShortcutRecorder.record(keyCode:flags:)`
// did on main: stop and keep the old shortcut, record the new one, or show
// which refusal.

/// The virtual key codes of Space, F5, F12 and Escape.
private let space = 49, functionKey5 = 96, functionKey12 = 111, escape = 53

private func recording(
    _ keyCode: Int, _ modifiers: ShortcutModifiers, besides other: GlobalShortcut? = nil,
) -> GlobalShortcut.Recording {
    GlobalShortcut.recording(keyCode: keyCode, modifiers: modifiers, besides: other)
}

@Test(arguments: [
    nil, .commandBar, .sessionSwitcher, GlobalShortcut(keyCode: 53, modifiers: .option),
] as [GlobalShortcut?])
func `the Escape key alone stops recording and keeps the old shortcut, whatever the other one is`(
    other: GlobalShortcut?,
) {
    #expect(recording(escape, [], besides: other) == .cancel)
}

@Test func `the Escape key with a modifier is a key like any other`() throws {
    #expect(recording(escape, .shift) == .refuseNoModifier)
    #expect(try recording(escape, .option) == .record(#require(GlobalShortcut(keyCode: escape, modifiers: .option))))
    #expect(try recording(escape, .control) == .record(#require(GlobalShortcut(keyCode: escape, modifiers: .control))))
    #expect(recording(escape, .command) == .refuseAppCommand)
    #expect(recording(escape, [.command, .shift]) == .refuseAppCommand)
}

@Test(arguments: [0, 13, space, functionKey5, functionKey12, 36, 125])
func `a key without command, control or option is refused for want of one`(keyCode: Int) {
    #expect(recording(keyCode, []) == .refuseNoModifier)
    #expect(recording(keyCode, .shift) == .refuseNoModifier)
}

@Test(arguments: [0, 12, 13, 36, 53, 123, 126])
func `command alone or with shift on a letter, Return, Escape or an arrow is refused as an app's command`(
    keyCode: Int,
) {
    #expect(recording(keyCode, .command) == .refuseAppCommand)
    #expect(recording(keyCode, [.command, .shift]) == .refuseAppCommand)
}

@Test(arguments: [space, functionKey5, functionKey12, 122])
func `command on Space or an F-key is recorded`(keyCode: Int) throws {
    for modifiers in [ShortcutModifiers.command, [.command, .shift]] {
        let shortcut = try #require(GlobalShortcut(keyCode: keyCode, modifiers: modifiers))
        #expect(recording(keyCode, modifiers) == .record(shortcut))
    }
}

@Test func `a key with control or option is recorded, command with them too`() throws {
    for modifiers in [ShortcutModifiers.option, .control, [.control, .option, .command], .all] {
        let shortcut = try #require(GlobalShortcut(keyCode: 0, modifiers: modifiers))
        #expect(recording(0, modifiers) == .record(shortcut), "\(modifiers)")
    }
}

@Test(arguments: Array(54 ... 63))
func `a modifier key itself is refused, as an app's command while command alone is held`(keyCode: Int) {
    #expect(recording(keyCode, .option) == .refuseNoModifier)
    #expect(recording(keyCode, [.control, .option]) == .refuseNoModifier)
    #expect(recording(keyCode, .command) == .refuseAppCommand)
}

@Test func `a key code outside 0 to 127 is refused`() {
    #expect(recording(128, .option) == .refuseNoModifier)
    #expect(recording(-1, [.control, .command]) == .refuseNoModifier)
    #expect(recording(128, .command) == .refuseAppCommand)
}

@Test func `the other global shortcut's keys are refused, and the rest recorded`() throws {
    #expect(recording(space, .option, besides: .commandBar) == .refuseOther)
    #expect(recording(48, .option, besides: .sessionSwitcher) == .refuseOther)
    #expect(try recording(space, [.option, .shift], besides: .commandBar)
        == .record(#require(GlobalShortcut(keyCode: space, modifiers: [.option, .shift]))))
    #expect(recording(48, .option, besides: .commandBar) == .record(.sessionSwitcher))
    #expect(recording(space, .option) == .record(.commandBar))
    let optionEscape = try #require(GlobalShortcut(keyCode: escape, modifiers: .option))
    #expect(recording(escape, .option, besides: optionEscape) == .refuseOther)
}

@Test func `a refused key is refused for its own reason before the other shortcut is looked at`() {
    let commandW = 13
    #expect(recording(commandW, .command, besides: .commandBar) == .refuseAppCommand)
    #expect(recording(space, [], besides: .commandBar) == .refuseNoModifier)
}
