import Foundation

/// When the app asks a second time to come forward, after it asked with the
/// app in front as the source.
///
/// Right after the menu bar item's menu closes, the menu bar can hand the
/// front straight back to the app that was in front, before this app became
/// active. Settings… with the main window open stayed behind it that way
/// (card #243). The app then asks once more, and only then.
public enum FrontRetry {
    /// How long after the first request a second one may follow. The menu bar
    /// hands the front back within a few milliseconds.
    public static let limit: TimeInterval = 1

    /// Whether the app asks again when the app with `activated` as its
    /// process ID became active at `now`, after the app asked at `asked`
    /// with `source` in front: only when `source` took the front back while
    /// this app is not active, before ``limit`` passed.
    public static func asksAgain(
        activated: Int32, source: Int32, isAppActive: Bool, asked: Date, now: Date,
    ) -> Bool {
        activated == source && !isAppActive && now.timeIntervalSince(asked) < limit
    }
}
