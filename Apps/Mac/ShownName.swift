import DontBurnCore
import Foundation

extension String {
    /// A workspace's, a project's or a preset's name as shown: as typed, or
    /// "Unnamed" when it is blank, see ``isBlank``.
    var shownName: String {
        isBlank ? String(localized: "Unnamed") : self
    }

    /// A note as it is saved, see ``Swift/String/savedNote``: one line, its
    /// line breaks as spaces, or `nil` for a blank one, which shows nothing.
    var shownNote: String? {
        let note = savedNote
        return note.isEmpty ? nil : note
    }
}
