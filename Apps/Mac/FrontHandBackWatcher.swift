import AppKit
import DontBurnCore

/// Gives the front back to the app the user was in before this one when the
/// app's last window to work in closes, as ``FrontHandBack`` decides.
///
/// Settings and the main window count alike, in either order, also when
/// Settings was never opened. Kept for the life of the app. When that app has
/// quit meanwhile, activating it fails, and the front stays.
@MainActor
final class FrontHandBackWatcher {
    /// The app the user was in last before this one: the one in front at the
    /// launch, then the last other app that became active, or `nil` while
    /// there was none.
    private var appBefore: NSRunningApplication?
    private var observers: [any NSObjectProtocol] = []

    init() {
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let frontmost = NSWorkspace.shared.frontmostApplication
        appBefore = frontmost?.processIdentifier == ownProcess ? nil : frontmost
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main,
            ) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let app, app.processIdentifier != ownProcess else { return }
                MainActor.assumeIsolated { self?.appBefore = app }
            },
            // Delivered as it is posted, while the closing window is still on screen.
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: nil, queue: .main,
            ) { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                MainActor.assumeIsolated { self?.windowWillClose(window) }
            },
        ]
    }

    private func windowWillClose(_ window: NSWindow) {
        let others = NSApplication.shared.windows.filter { $0 !== window }.map(FrontHandBack.Window.init)
        if FrontHandBack.isDue(
            closing: FrontHandBack.Window(window), others: others, isAppActive: NSApplication.shared.isActive,
        ) {
            appBefore?.activate(from: .current)
        }
    }
}

@MainActor
private extension FrontHandBack.Window {
    init(_ window: NSWindow) {
        self.init(canBecomeMain: window.canBecomeMain, isVisible: window.isVisible, isSheet: window.isSheet)
    }
}
