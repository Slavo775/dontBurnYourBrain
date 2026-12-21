/// When closing one of the app's windows gives the front back to the app the
/// user was in before this one.
///
/// The app has no Dock icon, so once its last window to work in closes it
/// shows nothing, yet it would keep the front, and the keys would land in it.
/// Settings and the main window count alike, in either order. Panels, the
/// menu bar item's window, menus, alerts and sheets do not.
public enum FrontHandBack {
    /// One of the app's windows, in plain values.
    public struct Window: Equatable, Sendable {
        /// Whether the window can become main: one with a title bar or a
        /// resize control that is not a panel.
        public var canBecomeMain: Bool
        /// Whether the window is on screen, on any Space. A minimized window is not.
        public var isVisible: Bool
        /// Whether the window is a sheet, which belongs to the window it is attached to.
        public var isSheet: Bool

        /// A window that can become main when `canBecomeMain`, is on screen
        /// when `isVisible`, and is a sheet when `isSheet`.
        public init(canBecomeMain: Bool, isVisible: Bool, isSheet: Bool) {
            self.canBecomeMain = canBecomeMain
            self.isVisible = isVisible
            self.isSheet = isSheet
        }

        /// Whether the user works in the window by itself, now.
        var isOpenToWorkIn: Bool {
            isVisible && canBecomeMain && !isSheet
        }
    }

    /// Whether closing `closing`, while the app's other windows are `others`,
    /// gives the front back: only while the app is active, only when
    /// `closing` is a window to work in, and only when none of `others` is one.
    ///
    /// Read as the window starts to close, while it is still on screen.
    public static func isDue(closing: Window, others: [Window], isAppActive: Bool) -> Bool {
        isAppActive && closing.isOpenToWorkIn && !others.contains(where: \.isOpenToWorkIn)
    }
}
