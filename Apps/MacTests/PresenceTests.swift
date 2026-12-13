import AppKit
import Testing

/// An idle time that the test sets.
@MainActor
private final class SetIdleTime: IdleTimeReading {
    var seconds: TimeInterval = 0

    func secondsSinceLastInput() -> TimeInterval {
        seconds
    }
}

/// A screen lock that the test sets.
@MainActor
private final class SetLock {
    var isLocked = false
}

/// Card #187: whether he is at the Mac, for the planned blocks that start by
/// themselves, read from a stand-in idle time and screen lock with a threshold
/// of 10 minutes. The sleep and the wake are posted to this test process
/// only, never to the system, so the tests run one at a time.
@MainActor
@Suite(.serialized)
struct PresenceTests {
    private let idle = SetIdleTime()

    private func presence(locked: @escaping @MainActor () -> Bool = { false }) -> Presence {
        Presence(idleTime: idle, threshold: { 600 }, isLocked: locked)
    }

    @Test func `the launch counts as a return, idle up to the threshold is away, and his next input is back`() {
        let presence = presence()
        #expect(presence.read() != nil)

        idle.seconds = 599
        #expect(presence.read() != nil)
        idle.seconds = 600
        #expect(presence.read() == nil)
        idle.seconds = 900
        #expect(presence.read() == nil)

        idle.seconds = 2
        let back = presence.read()
        #expect(back != nil)
        // Read again, the return stays where it was.
        idle.seconds = 3
        #expect(presence.read() == back)
    }

    @Test func `a locked screen is away even right after input, and input from before the lock is no return`() {
        let lock = SetLock()
        let presence = presence { lock.isLocked }
        #expect(presence.read() != nil)

        lock.isLocked = true
        #expect(presence.read() == nil)
        // Unlocked, with the last input still from before the lock.
        lock.isLocked = false
        idle.seconds = 5
        #expect(presence.read() == nil)
    }

    @Test func `sleep is away until input after the wake, so a wake with no input is no return`() {
        let presence = presence()
        #expect(presence.read() != nil)
        let center = NSWorkspace.shared.notificationCenter

        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(presence.read() == nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        idle.seconds = 1
        #expect(presence.read() == nil)
    }
}
