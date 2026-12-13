import DontBurnCore
import Foundation

/// Keeping the latest break with nothing running, the last break length and
/// the last break notes across launches.
extension Countdown {
    static let breakMinutesKey = "break.lastMinutes"
    private static let idleBreakStartKey = "break.idle.start"
    private static let idleBreakEndKey = "break.idle.end"
    private static let idleBreakNoteKey = "break.idle.note"
    private static let recentBreakNotesKey = "break.recentNotes"

    /// The latest break with nothing running kept in `defaults`, with its
    /// note checked as ``IdleBreak/init(start:end:note:)`` checks it, or
    /// `nil` when none is kept or its times are damaged. A note that is not
    /// text counts as none.
    static func storedIdleBreak(in defaults: UserDefaults) -> IdleBreak? {
        guard let start = defaults.object(forKey: idleBreakStartKey) as? Date,
              let end = defaults.object(forKey: idleBreakEndKey) as? Date
        else { return nil }
        return IdleBreak(start: start, end: end, note: defaults.object(forKey: idleBreakNoteKey) as? String ?? "")
    }

    /// The last break notes kept in `defaults`, checked as
    /// ``BreakNote/recent(readBack:)`` checks them.
    static func storedBreakNotes(in defaults: UserDefaults) -> [String] {
        BreakNote.recent(readBack: defaults.object(forKey: recentBreakNotesKey))
    }

    /// Keeps the latest break with nothing running, its note, the last break
    /// length and the last break notes in the defaults, writing only what
    /// changed. A break without a note, or no break, removes the note kept.
    func saveBreaks() {
        guard let defaults else { return }
        if let lastBreakMinutes, defaults.integer(forKey: Self.breakMinutesKey) != lastBreakMinutes {
            defaults.set(lastBreakMinutes, forKey: Self.breakMinutesKey)
        }
        Self.keep(idleBreak?.start, forKey: Self.idleBreakStartKey, in: defaults)
        Self.keep(idleBreak?.end, forKey: Self.idleBreakEndKey, in: defaults)
        Self.keep(idleBreak.flatMap { $0.note.isEmpty ? nil : $0.note }, forKey: Self.idleBreakNoteKey, in: defaults)
        Self.keep(recentBreakNotes.isEmpty ? nil : recentBreakNotes, forKey: Self.recentBreakNotesKey, in: defaults)
    }

    /// Writes `value` for `key` in `defaults`, or removes it for `nil`,
    /// unless the raw value kept is that already. So a damaged value is
    /// replaced and a kept one is not written again.
    private static func keep<Value: Equatable>(_ value: Value?, forKey key: String, in defaults: UserDefaults) {
        let stored = defaults.object(forKey: key)
        let isKept = value.map { stored as? Value == $0 } ?? (stored == nil)
        if !isKept {
            defaults.set(value, forKey: key)
        }
    }
}
