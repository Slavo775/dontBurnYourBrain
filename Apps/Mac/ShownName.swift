import DontBurnCore
import Foundation

extension String {
    var shownName: String {
        isBlank ? String(localized: "Unnamed") : self
    }

    /// A note as one line, its line breaks shown as spaces, or `nil` for a
    /// blank one, which shows nothing.
    var shownNote: String? {
        isBlank ? nil : split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
