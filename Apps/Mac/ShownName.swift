import DontBurnCore
import Foundation

extension String {
    /// A workspace's, a project's or a preset's name as shown: as typed, or
    /// "Unnamed" when it is blank, see ``isBlank``.
    var shownName: String {
        isBlank ? String(localized: "Unnamed") : self
    }

    /// A note as one line, its line breaks shown as spaces, or `nil` for a
    /// blank one, which shows nothing.
    var shownNote: String? {
        isBlank ? nil : split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
