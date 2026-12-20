@testable import DontBurnCore
import Testing

// Card #152: the keys of an open issue picker, wherever it shows. Each
// expected outcome is what `IssuePicker.handle(_:close:take:)` and
// `handleNewTaskKey` did on main: `passOn` where they returned false,
// `keepsMeaning` where they returned `nil`, `used` where they returned true
// and did nothing more, and `close`, `take` and `addNewTask` where they
// called those.

private let checkout = SampleData.issues[0]
private let release = SampleData.issues[2]
private let timeout = SampleData.otherIssues[0]

/// A picker without a tracker whose lines that do something are, in order:
/// open ACM-412, take ACM-412 off, ACM-436 and ACM-398.
@MainActor
private func listPicker() -> IssuePicker {
    IssuePicker(title: "Web shop", current: checkout, earlier: [timeout, release], tracker: nil, clock: SkippingClock())
}

/// A picker for Web shop's own tasks: its open task, then "New task…".
@MainActor
private func taskPicker(_ desk: TaskStartDesk) -> IssuePicker {
    IssuePicker(
        title: "Web shop", current: nil, earlier: [], tracker: nil, clock: SkippingClock(), taskProject: desk.webShop,
    )
}

/// A key for the picker, as `PressedKey.typed` makes one, by key code.
private func key(_ keyCode: Int, _ modifiers: ShortcutModifiers = [], repeat isRepeat: Bool = false) -> PressedKey {
    PressedKey(keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat)
}

// MARK: - The list

@MainActor
@Test func `in the list the arrow keys move over the lines that do something and stop at the first and the last`() {
    let picker = listPicker()
    #expect(picker.lines == ["#current", "open ACM-412", "take ACM-412 off", "#earlier", "ACM-436", "ACM-398"])
    #expect(picker.selectedRow == picker.rows[1])

    #expect(picker.press(.upArrow, isComposing: false) == .used)
    #expect(picker.selectedRow == picker.rows[1])
    for expected in [2, 4, 5, 5] {
        #expect(picker.press(.downArrow, isComposing: false) == .used)
        #expect(picker.selectedRow == picker.rows[expected])
    }
    #expect(picker.press(.upArrow, isComposing: false) == .used)
    #expect(picker.selectedRow == .issue(timeout))
}

@MainActor
@Test func `a held arrow key moves the selection again on each repeat`() {
    let picker = listPicker()

    #expect(picker.press(.downArrow.held, isComposing: false) == .used)
    #expect(picker.press(.downArrow.held, isComposing: false) == .used)
    #expect(picker.selectedRow == .issue(timeout))
    #expect(picker.press(.upArrow.held, isComposing: false) == .used)
    #expect(picker.selectedRow == .takeOff(key: "ACM-412"))
}

@MainActor
@Test func `with no line to choose the arrows and Return are still the picker's, and nothing is taken`() {
    let picker = IssuePicker(title: "Globex", current: nil, earlier: [], tracker: nil, clock: SkippingClock())
    #expect(picker.rows.allSatisfy { !$0.isChoosable })

    #expect(picker.press(.downArrow, isComposing: false) == .used)
    #expect(picker.press(.upArrow, isComposing: false) == .used)
    #expect(picker.selectedRow == nil)
    #expect(picker.press(.returnKey(), isComposing: false) == .used)
    #expect(picker.press(.returnKey(keypad: true), isComposing: false) == .used)
}

@MainActor
@Test(arguments: PanelKeys.everyModifier)
func `the Return or Enter key takes the selected line with any modifier, once while held`(
    modifiers: ShortcutModifiers,
) throws {
    let picker = listPicker()
    let address = try #require(checkout.webAddress)

    #expect(picker.press(.returnKey(modifiers), isComposing: false) == .take(.open(key: "ACM-412", address: address)))
    _ = picker.press(.downArrow, isComposing: false)
    #expect(picker.press(.returnKey(modifiers, keypad: true), isComposing: false) == .take(.takeOff(key: "ACM-412")))
    #expect(picker.press(.returnKey(modifiers, repeat: true), isComposing: false) == .used)
    #expect(picker.press(.returnKey(modifiers, repeat: true, keypad: true), isComposing: false) == .used)
}

@MainActor
@Test func `the Return key on New task opens its page and takes nothing, but not while held`() throws {
    let desk = try TaskStartDesk()
    let picker = taskPicker(desk)
    #expect(picker.lines == ["#tasks", desk.footer.id.uuidString, "new task"])
    _ = picker.press(.downArrow, isComposing: false)
    #expect(picker.selectedRow == .newTask)

    #expect(picker.press(.returnKey(repeat: true), isComposing: false) == .used)
    #expect(picker.newTask == nil)
    #expect(picker.press(.returnKey(), isComposing: false) == .used)
    #expect(picker.newTask == IssuePicker.NewTask(title: ""))
}

@MainActor
@Test(arguments: PanelKeys.everyModifier)
func `the Escape key closes the picker with any modifier, held or not, and keeps the selection`(
    modifiers: ShortcutModifiers,
) {
    let picker = listPicker()
    _ = picker.press(.downArrow, isComposing: false)

    #expect(picker.press(.escape(modifiers), isComposing: false) == .close)
    #expect(picker.press(.escape(modifiers, repeat: true), isComposing: false) == .close)
    #expect(picker.selectedRow == .takeOff(key: "ACM-412"))
}

/// ←, →, Tab, Delete, Space and A, which the picker itself does not act on.
private let otherKeyCodes = [123, 124, 48, 51, 49, 0]

@MainActor
@Test(arguments: otherKeyCodes)
func `any other key types into the field without command or control, and keeps its meaning with either`(keyCode: Int) {
    let picker = listPicker()

    for modifiers in PanelKeys.everyModifier {
        let typesIntoField = modifiers.isDisjoint(with: [.command, .control])
        let expected: IssuePicker.KeyOutcome = typesIntoField ? .passOn : .keepsMeaning
        #expect(picker.press(key(keyCode, modifiers), isComposing: false) == expected, "\(modifiers)")
        #expect(picker.press(key(keyCode, modifiers, repeat: true), isComposing: false) == expected, "\(modifiers)")
    }
    #expect(picker.selectedRow == picker.rows[1])
}

// MARK: - While an input method composes

@MainActor
@Test func `while an input method composes every key is the field's, on the list and on the New task page`() throws {
    let desk = try TaskStartDesk()
    let picker = taskPicker(desk)
    let keys: [PressedKey] = [
        .escape(), .returnKey(), .returnKey(keypad: true), .downArrow, .upArrow, .typed("a", .command), .typed("a"),
    ]

    for key in keys {
        #expect(picker.press(key, isComposing: true) == .passOn, "\(key)")
    }
    #expect(picker.selectedRow == picker.rows[1])
    #expect(picker.newTask == nil)

    _ = picker.choose(.newTask)
    for key in keys {
        #expect(picker.press(key, isComposing: true) == .passOn, "\(key)")
    }
    #expect(picker.newTask != nil)
}

// MARK: - The New task page

/// A picker for Web shop's tasks with its New task page open.
@MainActor
private func newTaskPage(_ desk: TaskStartDesk) -> IssuePicker {
    let picker = taskPicker(desk)
    _ = picker.choose(.newTask)
    return picker
}

@MainActor
@Test(arguments: PanelKeys.everyModifier)
func `on the New task page Escape goes back to the list, with any modifier and when held`(
    modifiers: ShortcutModifiers,
) throws {
    let desk = try TaskStartDesk()
    let picker = newTaskPage(desk)
    #expect(picker.press(.escape(modifiers), isComposing: false) == .used)
    #expect(picker.newTask == nil)

    let held = newTaskPage(desk)
    #expect(held.press(.escape(modifiers, repeat: true), isComposing: false) == .used)
    #expect(held.newTask == nil)
}

@MainActor
@Test(arguments: PanelKeys.everyModifier)
func `on the New task page Return or Enter adds the task with any modifier, once while held`(
    modifiers: ShortcutModifiers,
) throws {
    let picker = try newTaskPage(TaskStartDesk())

    #expect(picker.press(.returnKey(modifiers), isComposing: false) == .addNewTask)
    #expect(picker.press(.returnKey(modifiers, keypad: true), isComposing: false) == .addNewTask)
    #expect(picker.press(.returnKey(modifiers, repeat: true), isComposing: false) == .used)
    #expect(picker.newTask != nil)
}

@MainActor
@Test func `on the New task page the arrows are the fields', and a key with command or control keeps its meaning`(
) throws {
    let picker = try newTaskPage(TaskStartDesk())
    let selected = picker.selectedRow

    #expect(picker.press(.downArrow, isComposing: false) == .passOn)
    #expect(picker.press(.upArrow, isComposing: false) == .passOn)
    #expect(picker.selectedRow == selected)
    for keyCode in otherKeyCodes {
        #expect(picker.press(key(keyCode), isComposing: false) == .passOn, "\(keyCode)")
        #expect(picker.press(key(keyCode, [.option, .shift]), isComposing: false) == .passOn, "\(keyCode)")
        #expect(picker.press(key(keyCode, .command), isComposing: false) == .keepsMeaning, "\(keyCode)")
        #expect(picker.press(key(keyCode, .control), isComposing: false) == .keepsMeaning, "\(keyCode)")
    }
    #expect(picker.newTask != nil)
}
