import Foundation

/// A key without ⌘, ⌃ or ⌥ on the custom block form, the panel's page for a
/// block of any length with a note, and what it does there.
///
/// Return or the keypad's Enter starts the block, and Escape goes back to the
/// list, each once per press: its repeats do nothing. Every other key passes
/// on, to the field with the focus. While an input method composes text in a
/// field, as for an accent or a word in Japanese, every key goes to it,
/// Return and Escape too.
public enum CustomBlockKey: Equatable, Sendable {
    /// Return or the keypad's Enter.
    case `return`
    /// Escape.
    case escape
    /// Any other key.
    case other

    /// What the form does with a key.
    public enum Intent: Equatable, Sendable {
        /// Starts the block.
        case start
        /// Goes back to the list.
        case goBack
        /// Nothing, and the key goes no further: a repeat of one that acts.
        case held
        /// Passes the key on, to the field with the focus.
        case passOn
    }

    /// What the key does while an input method `isComposing` text in a field
    /// or not, on its first press or, when `isRepeat`, held down.
    public func intent(isComposing: Bool, isRepeat: Bool) -> Intent {
        guard !isComposing else { return .passOn }
        return switch self {
        case .return: isRepeat ? .held : .start
        case .escape: isRepeat ? .held : .goBack
        case .other: .passOn
        }
    }
}
