/// The keys of the open form that says something of an issue.
public extension IssueStep {
    /// What a key did on the form, and what is left for its owner to do.
    enum KeyOutcome: Equatable, Sendable {
        /// The key was the form's, and nothing is left to do.
        case used
        /// Goes back. Nothing is said.
        case goBack
        /// Tells the tracker, see ``IssueSteps/confirm()``.
        case confirm
        /// Passes the key on, to the field with the focus.
        case passOn
        /// Leaves the key to the app: one with ⌘ or ⌃ keeps its meaning.
        case keepsMeaning
    }

    /// Presses `key` on the form, while an input method `isComposing` text
    /// in its field or not, and returns what is left to do.
    ///
    /// Its text may have several lines, so Return adds one, and ⌘Return, or
    /// ⌘ with the keypad's Enter, confirms, once while it is held. Escape
    /// goes back. Any other key without ⌘ or ⌃ types, so no key of the timer
    /// acts, and one with ⌘ or ⌃ keeps its meaning. While an input method is
    /// still composing, every key is its own.
    func press(_ key: PressedKey, isComposing: Bool) -> KeyOutcome {
        guard !isComposing else { return .passOn }
        if key.isEscape {
            return .goBack
        }
        if key.isReturn, key.modifiers.contains(.command) {
            return key.isRepeat ? .used : .confirm
        }
        return key.modifiers.isDisjoint(with: [.command, .control]) ? .passOn : .keepsMeaning
    }
}
