import AppKit
import DontBurnCore

/// Shows the main window when another program opens this app's own address,
/// as the owner's other tools do. See ``DontBurnCore/AppAddress``.
///
/// macOS sends an address as an Apple event, also the one that started the
/// app. AppKit takes those itself until the app says otherwise, and hands the
/// first one out once the app began to finish its launch. So this listens
/// from that moment on, not earlier and not later.
@MainActor
final class AppAddressListener: NSObject {
    private let bundleIdentifier: String
    private let showWindow: () -> Void

    /// Listens for the address of the build with `bundleIdentifier`, and calls
    /// `showWindow` for it. Without an identifier there is no address, and `nil`.
    init?(bundleIdentifier: String? = Bundle.main.bundleIdentifier, showWindow: @escaping () -> Void) {
        guard let bundleIdentifier else { return nil }
        self.bundleIdentifier = bundleIdentifier
        self.showWindow = showWindow
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(listen(_:)), name: NSApplication.willFinishLaunchingNotification, object: nil,
        )
    }

    @objc private func listen(_: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(take(_:replyingWith:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL),
        )
    }

    /// Takes an address that any program may have sent. Only the one exact
    /// address does anything, and it only shows the window.
    @objc private func take(_ event: NSAppleEventDescriptor, replyingWith _: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              AppAddress.asksForWindow(text, bundleIdentifier: bundleIdentifier)
        else { return }
        showWindow()
    }
}
