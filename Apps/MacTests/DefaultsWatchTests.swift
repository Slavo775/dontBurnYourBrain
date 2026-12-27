import DontBurnCore
import Foundation
import Testing

/// Card #264: which writes to the defaults refresh the countdown. Each test
/// has a domain of its own, so nothing is left in the test's defaults.
@MainActor
struct DefaultsWatchTests {
    /// How often the watch called.
    @MainActor
    final class Calls {
        var count = 0
    }

    private let name = "DefaultsWatchTests.\(UUID().uuidString)"

    /// Writes `value`, and tells of a change as macOS does, whenever its own word comes.
    private func set(_ value: Any, forKey key: String, in defaults: UserDefaults) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
    }

    /// Runs `body` with a watch over the alerts' switches in a domain of its own.
    private func withWatch(_ body: (UserDefaults, Calls) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.register(defaults: AlertKind.defaults)
        let calls = Calls()
        let watch = DefaultsWatch(AlertKind.switchKeys, in: defaults) { calls.count += 1 }
        try withExtendedLifetime(watch) { try body(defaults, calls) }
    }

    @Test func `each switch of the alerts is told once as it changes, and not when it is set as it is`() throws {
        try withWatch { defaults, calls in
            for (number, key) in AlertKind.switchKeys.enumerated() {
                let isOn = defaults.bool(forKey: key)

                set(!isOn, forKey: key, in: defaults)
                #expect(calls.count == number + 1)
                set(!isOn, forKey: key, in: defaults)
                #expect(calls.count == number + 1)
            }
        }
    }

    @Test func `the main window's frame and any other write are not told`() throws {
        try withWatch { defaults, calls in
            set("100 100 860 560 0 0 1800 1125 ", forKey: "NSWindow Frame MainWindow", in: defaults)
            set("100 100 861 560 0 0 1800 1125 ", forKey: "NSWindow Frame MainWindow", in: defaults)
            set(true, forKey: "something.else", in: defaults)

            #expect(calls.count == 0)
        }
    }
}
