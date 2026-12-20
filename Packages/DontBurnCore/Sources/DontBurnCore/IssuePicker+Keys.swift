/// The keys of an open picker, wherever it shows: in the panel, in the
/// sessions' column or in a sheet.
public extension IssuePicker {
    /// What a key did on the picker, and what is left for its owner to do.
    enum KeyOutcome: Equatable, Sendable {
        /// The key was the picker's, and nothing is left to do.
        case used
        /// Closes the picker.
        case close
        /// Takes `row`, as a click on it does.
        case take(Row)
        /// Adds the New task page's task and takes it, see ``addNewTask()``.
        case addNewTask
        /// Passes the key on, to the field with the focus.
        case passOn
        /// Leaves the key to the app: one with ⌘ or ⌃ keeps its meaning.
        case keepsMeaning
    }

    /// Presses `key` on the picker, while an input method `isComposing`
    /// text in its field or not, and returns what is left to do.
    ///
    /// Escape closes only the picker, ↑ and ↓ move its selection, on each
    /// repeat too, and Return or the keypad's Enter takes the selected line,
    /// once while it is held, as ``choose(_:)`` hands it on. On the New task
    /// page, Escape goes back to the list and Return adds the task, once
    /// while it is held. Any other key without ⌘ or ⌃ types into a field, so
    /// no key around it acts, and one with ⌘ or ⌃ keeps its meaning. While an
    /// input method is still composing, every key is its own.
    func press(_ key: PressedKey, isComposing: Bool) -> KeyOutcome {
        guard !isComposing else { return .passOn }
        if newTask != nil {
            return pressOnNewTask(key)
        }
        switch key.keyCode {
        case 53:
            return .close
        // ↑
        case 126:
            moveSelection(by: -1)
            return .used
        // ↓
        case 125:
            moveSelection(by: 1)
            return .used
        case 36, 76:
            guard !key.isRepeat, let row = selectedRow.flatMap(choose) else { return .used }
            return .take(row)
        default:
            return Self.typedOutcome(of: key)
        }
    }

    /// Presses `key` on the New task page.
    private func pressOnNewTask(_ key: PressedKey) -> KeyOutcome {
        switch key.keyCode {
        case 53:
            closeNewTask()
            return .used
        case 36, 76:
            return key.isRepeat ? .used : .addNewTask
        default:
            return Self.typedOutcome(of: key)
        }
    }

    /// A key the picker does not act on: it types into a field without ⌘ or
    /// ⌃, and keeps its meaning with either.
    private static func typedOutcome(of key: PressedKey) -> KeyOutcome {
        key.modifiers.isDisjoint(with: [.command, .control]) ? .passOn : .keepsMeaning
    }
}
