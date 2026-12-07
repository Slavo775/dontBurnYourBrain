import AppKit
import SwiftUI

/// A button that opens the Settings window and brings it in front of other apps,
/// on the display that was clicked, also over an app in full screen.
///
/// The app has no Dock icon, so its windows open behind the active app unless
/// the app is activated and the window is ordered front by hand. When Settings
/// closes, the app the user was in right before this app became active gets
/// the front back.
struct OpenSettingsButton: View {
    /// The window's navigation, to open it on the Sessions tab, or `nil` to
    /// open it as it was left.
    var sessionsTab: SettingsNavigation?

    @Environment(\.openSettings) private var openSettings

    /// The app the user was in last before this one, while Settings is open,
    /// to hand the front back to when it closes.
    private static var appBefore: NSRunningApplication?
    /// The one task that waits for Settings to close, while it is open.
    private static var waitingForClose: Task<Void, Never>?

    var body: some View {
        Button(sessionsTab == nil ? "Settings…" : "Open Settings, Sessions") {
            sessionsTab?.tab = .sessions
            let previous = NSWorkspace.shared.frontmostApplication
                .flatMap { $0.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : $0 }
            openSettings()
            let window = Self.window
            // SwiftUI makes the window `.fullScreenNone`, which keeps it off
            // another app's full-screen Space: the system then moves it to
            // another display. Only an auxiliary window may join that Space, as
            // the panels do. `.moveToActiveSpace` brings it to the Space in
            // front, not back to the one it was first opened on.
            window?.collectionBehavior.remove(.fullScreenNone)
            window?.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
            if let window {
                Self.place(window)
            }
            // `activate()` alone is declined while another app is active, even
            // after a click on the menu bar item, so the app asks with the
            // active app as the source.
            if let previous {
                NSRunningApplication.current.activate(from: previous)
            } else {
                NSApplication.shared.activate()
            }
            window?.makeKeyAndOrderFront(nil)
            if let window {
                // The last opening wins: the app in front now is the one to go back to.
                if let previous {
                    Self.appBefore = previous
                }
                if Self.waitingForClose == nil {
                    Self.giveFrontBack(when: window)
                }
            }
        }
        // A link to one tab takes no key, so ⌘ and comma keep their one meaning.
        .keyboardShortcut(sessionsTab == nil ? KeyboardShortcut(",") : nil)
    }

    private static var window: NSWindow? {
        NSApplication.shared.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }
    }

    /// Moves the window, at its size, into the visible frame of the display the
    /// pointer is on, which is the one that was clicked, unless it lies there
    /// already. A saved frame can be on another display, or partly off it.
    private static func place(_ window: NSWindow) {
        let pointer = NSEvent.mouseLocation
        guard let area = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame,
              !area.contains(window.frame)
        else { return }
        let size = window.frame.size
        // Centred, and when the display is too small, its top left corner stays on it.
        window.setFrameOrigin(NSPoint(
            x: max(area.minX, min(area.midX - size.width / 2, area.maxX - size.width)),
            y: min(area.maxY - size.height, max(area.minY, area.midY - size.height / 2)),
        ))
    }

    /// Keeps `appBefore` up to date while `window` is open, and when it closes,
    /// hands the front back to that app if this app still has the front and
    /// no other window of it is open to work in.
    ///
    /// The user can leave for another app and come back, by choosing Settings
    /// again or by clicking its window, so the app before is the one that was
    /// active last before this one, not the one in front at the first opening.
    private static func giveFrontBack(when window: NSWindow) {
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        // Tasks of their own, because they wait for the window to close, long
        // after the button's action has returned.
        waitingForClose = Task {
            let activations = Task {
                for await notification in NSWorkspace.shared.notificationCenter.notifications(
                    named: NSWorkspace.didActivateApplicationNotification,
                ) {
                    let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    // Both tasks run on the main actor, so once the window has
                    // closed, a late activation no longer changes the app before.
                    guard !Task.isCancelled, let app, app.processIdentifier != ownProcess else { continue }
                    appBefore = app
                }
            }
            for await _ in NotificationCenter.default.notifications(
                named: NSWindow.willCloseNotification, object: window,
            ) {
                break
            }
            activations.cancel()
            // Another window the user works in, such as the main window, keeps
            // the front. Panels never become main, and the menu bar item's
            // window has no title bar, so neither counts.
            let otherWindowOpen = NSApplication.shared.windows.contains {
                $0 !== window && $0.isVisible && $0.canBecomeMain
            }
            if NSApplication.shared.isActive, !otherWindowOpen {
                appBefore?.activate(from: .current)
            }
            appBefore = nil
            waitingForClose = nil
        }
    }
}
