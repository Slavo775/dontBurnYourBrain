import DontBurnCore
import Foundation

extension String {
    /// A workspace's, a project's or a preset's name as shown: as typed, or
    /// "Unnamed" when it is blank, see ``isBlank``.
    var shownName: String {
        isBlank ? String(localized: "Unnamed") : self
    }
}
