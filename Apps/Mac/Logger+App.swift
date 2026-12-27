import Foundation
import os

extension Logger {
    /// The app's log for `category`, under its bundle identifier, so Dev and Release keep theirs apart.
    static func app(_ category: String) -> Logger {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: category)
    }
}
