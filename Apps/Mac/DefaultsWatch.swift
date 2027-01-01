import Foundation

/// Tells when one of a few switches in the defaults changed, and stays quiet
/// for every other write there, such as the main window's frame, which AppKit
/// keeps again and again while the window moves.
///
/// It serves what lives as long as the app, so it never stops watching.
@MainActor
final class DefaultsWatch {
    private let keys: [String]
    private let defaults: UserDefaults
    /// The switches as they were last read.
    private var seen: [Bool]

    /// Watches the switches under `keys` in `defaults`, and calls `onChange`
    /// after each write that changed one.
    init(_ keys: [String], in defaults: UserDefaults, onChange: @escaping @MainActor () -> Void) {
        self.keys = keys
        self.defaults = defaults
        seen = keys.map(defaults.bool(forKey:))
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.look() == true {
                    onChange()
                }
            }
        }
    }

    /// Reads the switches again. Whether one changed since the last time.
    private func look() -> Bool {
        let now = keys.map(defaults.bool(forKey:))
        defer { seen = now }
        return now != seen
    }
}
