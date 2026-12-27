import AppKit

/// Tells when the Mac goes to sleep and when it woke.
///
/// It serves what lives as long as the app, so it never stops watching.
@MainActor
enum SleepWatch {
    /// Calls `willSleep` just before each sleep and `didWake` after each one.
    static func start(willSleep: @escaping @MainActor () -> Void, didWake: @escaping @MainActor () -> Void) {
        for (name, tell) in [
            (NSWorkspace.willSleepNotification, willSleep), (NSWorkspace.didWakeNotification, didWake),
        ] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { tell() }
            }
        }
    }
}
