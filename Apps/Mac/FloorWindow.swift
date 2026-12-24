import AppKit

/// The main window, which never gets shorter than 400 pt once it is open.
///
/// At each layout the hosting controller sets the window's smallest size to
/// its SwiftUI content's own. No page sets a height, so that let the window
/// shrink to 318 pt on Today and to 300 pt or less on the other pages. A page
/// that needs more than 400 pt still gets it, so nothing is cut.
final class FloorWindow: NSWindow {
    static let minimumHeight: CGFloat = 400

    override var contentMinSize: NSSize {
        get { super.contentMinSize }
        set { super.contentMinSize = NSSize(width: newValue.width, height: max(newValue.height, Self.minimumHeight)) }
    }
}
