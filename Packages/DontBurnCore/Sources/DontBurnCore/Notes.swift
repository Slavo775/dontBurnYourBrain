import Foundation

// A note is personal, as a meeting's title is: shown, never written to a
// log, a notification, the menu bar or an answer to a command from outside.

public extension String {
    /// The text as a note is saved: one line, each run of line breaks a
    /// space, without white space at either end. A note pasted over several
    /// lines so becomes one.
    var savedNote: String {
        split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the text can be a meeting's note: something is left of it
    /// once saved, see ``savedNote``. Every meeting entry needs one, since
    /// it names the meeting and goes to the tracker as the worklog's comment.
    var isMeetingNote: Bool {
        !savedNote.isEmpty
    }
}

/// The note of a break he takes: how a break keeps one, and his last few,
/// which "Break for" offers as quick picks.
public enum BreakNote {
    /// The longest note a break keeps, in characters. A longer one is cut.
    public static let limit = 200
    /// How many of his last notes "Break for" offers.
    public static let recentCount = 3

    /// `text` as a break keeps it: one line, see ``Swift/String/savedNote``,
    /// cut to ``limit`` characters.
    public static func checked(_ text: String) -> String {
        String(text.savedNote.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    /// `recent`, his last notes newest first, after a break that started
    /// with `note`: the note first, once, then the others, at most
    /// ``recentCount``. A blank note leaves them as they are.
    public static func recent(_ recent: [String], adding note: String) -> [String] {
        let note = checked(note)
        guard !note.isEmpty else { return recent }
        return Array(([note] + recent.filter { $0 != note }).prefix(recentCount))
    }

    /// His last notes read back from outside, such as from the defaults:
    /// for an array of strings, each one checked, in their order, with blank
    /// ones and repeats left out, at most ``recentCount``. Anything else
    /// gives none.
    public static func recent(readBack value: Any?) -> [String] {
        guard let notes = value as? [String] else { return [] }
        var kept: [String] = []
        for note in notes.lazy.map(checked) where !note.isEmpty && !kept.contains(note) {
            kept.append(note)
            if kept.count == recentCount {
                break
            }
        }
        return kept
    }
}
