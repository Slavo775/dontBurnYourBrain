import Foundation

/// A key without ⌘, ⌃ or ⌥ on "Break for", the panel's page of break
/// lengths under an optional note, and what it does there.
///
/// While the note field has no focus, as when the page opens, 1 to 4 start a
/// break of that length, Return or the keypad's Enter the preselected one, and
/// Escape closes the panel. Every other key passes on, so Tab puts the focus
/// in the field. While the field has the focus, digits, letters and B type
/// into it, Return or Enter starts the preselected length with the note, and
/// Escape takes the focus out of the field, so a second Escape closes the
/// panel. A key that acts does so once per press: its repeats do nothing.
/// While an input method composes text in the field, as for an accent or a
/// word in Japanese, every key goes to it, Return and Escape too.
public enum BreakLengthKey: Equatable, Sendable {
    /// A number key, from 0 to 9, on the row or the keypad.
    case digit(Int)
    /// Return or the keypad's Enter.
    case `return`
    /// Escape.
    case escape
    /// Any other key.
    case other

    /// What the page does with a key.
    public enum Intent: Equatable, Sendable {
        /// Starts a break of `minutes`, with the note.
        case start(minutes: Int)
        /// Takes the focus out of the note field.
        case leaveNote
        /// Closes the panel.
        case closePanel
        /// Nothing, and the key goes no further: a repeat of one that acts.
        case held
        /// Passes the key on, to the note field when it has the focus.
        case passOn
    }

    /// What the key does when the note field `isNoteFocused`, while an input
    /// method `isComposing` text in it or not, on its first press or, when
    /// `isRepeat`, held down, with `preselected` the length in minutes that
    /// Return starts.
    public func intent(isNoteFocused: Bool, isComposing: Bool = false, isRepeat: Bool, preselected: Int) -> Intent {
        guard !isComposing else { return .passOn }
        let intent: Intent = switch (self, isNoteFocused) {
        case (.return, _): .start(minutes: preselected)
        case (.escape, true): .leaveNote
        case (.escape, false): .closePanel
        case let (.digit(key), false): TimerEngine.breakLength(onKey: key).map { .start(minutes: $0) } ?? .passOn
        case (.digit, true), (.other, _): .passOn
        }
        return isRepeat && intent != .passOn ? .held : intent
    }
}

public extension TimerEngine {
    /// The length of a break, in minutes, read back from outside, such as
    /// the last one used: `minutes` when it is one of
    /// ``breakLengthChoices``, otherwise ``defaultBreakMinutes``.
    static func breakLength(remembered minutes: Int) -> Int {
        breakLengthChoices.contains(minutes) ? minutes : defaultBreakMinutes
    }

    /// The break length on number `key`, 1 for the shortest, or `nil` when no length is on it.
    static func breakLength(onKey key: Int) -> Int? {
        (1 ... breakLengthChoices.count).contains(key) ? breakLengthChoices[key - 1] : nil
    }
}
