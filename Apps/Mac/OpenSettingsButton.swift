import AppKit
import SwiftUI

/// A button that opens the Settings window and brings it in front of other apps,
/// on the display that was clicked, also over an app in full screen.
///
/// The app has no Dock icon, so its windows open behind the active app unless
/// the app asks to come forward, as ``FrontRequest`` does. When Settings
/// closes as the app's last window to work in, ``FrontHandBackWatcher`` gives
/// the front back.
struct OpenSettingsButton: View {
    /// What the button says.
    var title: LocalizedStringKey = "Settings…"
    /// The tab to open the window on, with the window's navigation, or `nil`
    /// to open it as it was left.
    var link: (tab: SettingsTab, navigation: SettingsNavigation)?

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button(title) {
            if let link {
                link.navigation.tab = link.tab
            }
            let previous = FrontRequest.otherFrontApp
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
            FrontRequest.shared.bringForward(window, from: previous)
        }
        // A link to one tab takes no key, so ⌘ and comma keep their one meaning.
        .keyboardShortcut(link == nil ? KeyboardShortcut(",") : nil)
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
}
