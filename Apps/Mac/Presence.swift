import AppKit
import DontBurnCore

/// Whether he is at the Mac, for the planned blocks that start by themselves.
///
/// He is away while the time since the last input reaches the threshold of
/// the question about time away, while the screen is locked, and from a sleep
/// until his first input after the wake, so a dark wake, such as Power Nap,
/// is no return. The launch counts as a return. It reads only how long there
/// was no input and whether the screen is locked, never what the input was.
///
/// Each read looks again, so it needs no timer while he is here. While a
/// block ``waitsForReturn`` and he is away, it looks every second, and calls
/// ``onReturn`` once he is back.
@MainActor
final class Presence {
    /// Whether a planned block waits for his return, so it looks for the
    /// return every second while he is away.
    var waitsForReturn = false {
        didSet {
            if !waitsForReturn || timer == nil {
                // From the run loop, so the return is never reported inside the caller's own refresh.
                schedule(in: 0)
            }
        }
    }

    /// Called once he is back while a block waits for him.
    var onReturn: (() -> Void)?

    private let idleTime: any IdleTimeReading
    private let threshold: @MainActor () -> TimeInterval
    private let isLocked: @MainActor () -> Bool
    /// When he came back after his last time away, or the launch, or `nil` while he is away.
    private var since: Date? = .now
    /// Input after this moment ends the time away: the last input before it,
    /// or when the screen was seen locked or the Mac woke.
    private var awayMark = Date.distantPast
    private var isAsleep = false
    private var timer: Timer?
    private var observers: [any NSObjectProtocol] = []

    /// A presence reading `idleTime`, away from `threshold` seconds without
    /// input on, and while `isLocked` says the screen is locked.
    init(
        idleTime: any IdleTimeReading, threshold: @escaping @MainActor () -> TimeInterval,
        isLocked: @escaping @MainActor () -> Bool = { AppleEvents.isScreenLocked },
    ) {
        self.idleTime = idleTime
        self.threshold = threshold
        self.isLocked = isLocked
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.macWillSleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.macDidWake() }
            },
        ]
    }

    /// When he came back, read now: his first input after his last time
    /// away, or the launch, or `nil` while he is away.
    func read() -> Date? {
        let now = Date.now
        let idle = idleTime.secondsSinceLastInput()
        let lastInput = now.addingTimeInterval(-idle)
        let locked = isLocked()
        if since != nil {
            if isAsleep || locked || idle >= threshold() {
                since = nil
                awayMark = locked ? now : lastInput
            }
        } else if !isAsleep, !locked, idle < threshold(), lastInput > awayMark.addingTimeInterval(1) {
            // A second of slack, since two readings of the same input differ by a little.
            since = lastInput
        }
        return since
    }

    private func macWillSleep() {
        isAsleep = true
        since = nil
        awayMark = .now
    }

    private func macDidWake() {
        isAsleep = false
        // Only input after the wake is a return.
        awayMark = .now
        schedule(in: 0)
    }

    private func look() {
        timer = nil
        guard waitsForReturn else { return }
        let wasAway = since == nil
        if read() == nil {
            schedule(in: 1)
        } else if wasAway {
            onReturn?()
        }
    }

    private func schedule(in seconds: TimeInterval) {
        timer?.invalidate()
        timer = nil
        guard waitsForReturn else { return }
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        // Common modes, so it keeps looking while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
