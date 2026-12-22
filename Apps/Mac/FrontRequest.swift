import AppKit
import DontBurnCore

/// Brings the app in front of the app the user is in, with the keyboard, and
/// a window in front of the app's other windows. Settings and the main window
/// come forward this one way.
///
/// The app has no Dock icon, so its windows open behind the active app unless
/// the app asks to come forward. `activate()` alone is declined while another
/// app is active, even after a click on the menu bar item or a key in the
/// panel, so the app asks with the active app as the source. When the menu bar
/// then hands the front straight back to that app, the app asks once more, as
/// ``FrontRetry`` decides.
@MainActor
final class FrontRequest {
    static let shared = FrontRequest()

    /// The app in front, or `nil` when it is this one.
    static var otherFrontApp: NSRunningApplication? {
        NSWorkspace.shared.frontmostApplication
            .flatMap { $0.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : $0 }
    }

    /// A request with the app in front as its source, which may be asked once more.
    private struct Pending {
        let source: NSRunningApplication
        let asked: Date
        /// The window it brought forward, or `nil` for none.
        let window: NSWindow?
    }

    /// The last request with a source, until this app became active or another app did.
    private var pending: Pending?
    private var observers: [any NSObjectProtocol] = []

    private init() {
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main,
            ) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let app else { return }
                MainActor.assumeIsolated { self?.didActivate(app) }
            },
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main,
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.pending = nil }
            },
        ]
    }

    /// Asks to come forward with `source` as the app in front, or plainly when
    /// it is `nil`, and makes `window` the key window in front, when there is one.
    func bringForward(_ window: NSWindow?, from source: NSRunningApplication? = otherFrontApp) {
        if let source {
            NSRunningApplication.current.activate(from: source)
            pending = Pending(source: source, asked: .now, window: window)
        } else {
            NSApplication.shared.activate()
            pending = nil
        }
        window?.makeKeyAndOrderFront(nil)
    }

    private func didActivate(_ app: NSRunningApplication) {
        // This app's own activation at the system's level says nothing yet: it may still be undone.
        guard let pending, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        self.pending = nil
        guard FrontRetry.asksAgain(
            activated: app.processIdentifier, source: pending.source.processIdentifier,
            isAppActive: NSApplication.shared.isActive, asked: pending.asked, now: .now,
        ) else { return }
        NSRunningApplication.current.activate(from: pending.source)
        // A window closed meanwhile stays closed.
        if let window = pending.window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
    }
}
