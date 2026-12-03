import DontBurnCore
import Foundation

extension SessionList.Row {
    /// The project's or the folder's name, as the row, the strip and the notification show it.
    var name: String {
        title.isEmpty ? String(localized: "Unknown folder") : title
    }

    /// The agent with its profile and terminal, without what is not known,
    /// such as "Claude (acme) in iTerm2".
    var source: String {
        switch (profile, terminal?.name) {
        case let (profile?, terminal?): String(localized: "Claude (\(profile)) in \(terminal)")
        case let (profile?, nil): String(localized: "Claude (\(profile))")
        case let (nil, terminal?): String(localized: "Claude in \(terminal)")
        case (nil, nil): String(localized: "Claude")
        }
    }
}
