import AppKit
import DontBurnCore
import SwiftUI

/// What the open strip shows.
@MainActor
@Observable
final class SwitcherStrip {
    /// The sessions and the selected one.
    var switcher = SessionSwitcher(list: SessionList(sessions: [], at: .distantPast) { _ in nil })
    /// The widest the strip may be, so it fits the screen it opens on.
    var maxWidth: CGFloat = 800
}

/// The session switcher: a strip in the middle of the screen with the mouse,
/// opened by its global shortcut from any app.
///
/// It opens with the first session that has Focus selected. Each further
/// press of the shortcut steps to the next one, and ⇧ with the shortcut's keys
/// steps back. Letting go of the shortcut's modifiers jumps to the selected
/// session through its row's Focus, so one Focus runs at a time, and nothing
/// is sent while the screen is locked or with the sample data. A press whose
/// modifiers are already up when it is handled jumps at once, without the
/// strip. Escape and a click elsewhere close it with no jump.
///
/// The strip is a borderless, non-activating key panel, as the command bar
/// is: it takes the keys without bringing the app forward, and they go back
/// to the app in front when it closes. Opening it closes the compact panel
/// and the command bar, and opening either closes it, because each closes
/// when it stops being the key window.
///
/// Whether the modifiers are up is read from `NSEvent.modifierFlags`, the
/// class property, while the strip is open, which needs no permission. A
/// global event monitor or an event tap would need Accessibility or Input
/// Monitoring.
@MainActor
final class SessionSwitcherController: NSObject, NSWindowDelegate {
    /// The global shortcut that opens the strip and steps through it.
    let shortcut: ShortcutSetting

    private let sessions: SessionColumn
    private let strip = SwitcherStrip()
    /// Kept while the strip is closed, as the command bar keeps its view.
    private lazy var content = NSHostingView(rootView: SessionSwitcherView(strip: strip))
    /// Looks at the modifiers while the strip is open.
    private var watch: Timer?

    /// The space kept between the strip and the screen's edges.
    private static let margin: CGFloat = 40
    /// How often the modifiers are looked at: often enough that the jump
    /// follows the release at once, and only while the strip is open.
    private static let watchInterval: TimeInterval = 1.0 / 60

    private lazy var panel: KeyPanel = {
        let panel = KeyPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true,
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        // The app is never active, so a panel that hides on deactivation would never show.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.contentView = content
        panel.delegate = self
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? true }
        return panel
    }()

    /// The switcher over the sessions of `sessions`, opened by `shortcut`,
    /// which it registers now when it is on.
    init(sessions: SessionColumn, shortcut: ShortcutSetting) {
        self.sessions = sessions
        self.shortcut = shortcut
        super.init()
        shortcut.onPress = { [weak self] in self?.press() }
        shortcut.apply()
    }

    /// Shows the strip as the shortcut would, `steps` steps on, for looking
    /// at it and capturing it by its window ID in the Dev build with the
    /// sample data. It opens as the key window, because a `KeyPanel` can
    /// become key, so it takes the keys from the start. Escape closes it, and
    /// so does a click elsewhere, and it is not shown again until the next
    /// start. Nothing watches the modifiers on it, so it never jumps.
    func showForScreenshots(steps: Int) {
        // Once the app runs, not while its scene is still being made.
        Task { [self] in
            strip.switcher = SessionSwitcher(list: sessions.listUnderAll())
            for _ in 0 ..< steps {
                strip.switcher.step(.forward)
            }
            place()
            panel.orderFrontRegardless()
        }
    }

    /// A press of the shortcut: opens the strip, or steps forward while it is open.
    private func press() {
        if panel.isVisible {
            step(.forward)
        } else {
            open()
        }
    }

    private func open() {
        // ponytail: the strip keeps the sessions it opened with, so a session
        // that changes while it is open shows so at the next opening. Renew it
        // on the column's events if the owner misses that.
        strip.switcher = SessionSwitcher(list: sessions.listUnderAll())
        guard !isLetGo else {
            jump()
            return
        }
        place()
        panel.makeKeyAndOrderFront(nil)
        announce()
        let watch = Timer(timeInterval: Self.watchInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.isLetGo == true {
                    self?.jump()
                }
            }
        }
        // Common modes, so it keeps looking while a menu tracks.
        RunLoop.main.add(watch, forMode: .common)
        self.watch = watch
    }

    /// Whether none of the shortcut's own modifiers is held now.
    private var isLetGo: Bool {
        shortcut.shortcut.isReleased(holding: GlobalShortcut.modifiers(of: NSEvent.modifierFlags))
    }

    /// Closes the strip, and focuses the selected session when there is one.
    private func jump() {
        let selected = strip.switcher.selected
        close()
        if let selected {
            sessions.focus(selected.id)
        }
    }

    private func close() {
        watch?.invalidate()
        watch = nil
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func step(_ direction: SessionSwitcher.Direction) {
        strip.switcher.step(direction)
        announce()
    }

    /// Escape closes with no jump. The shortcut's keys step forward, and with
    /// ⇧ added they step back, a held key again on each repeat, as macOS's
    /// own app switcher does. Every key is the strip's while it is open, so
    /// none reaches the app's menu, such as ⌘Q.
    private func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            close()
        } else if let direction = SessionSwitcher.direction(
            ofKey: Int(event.keyCode), modifiers: GlobalShortcut.modifiers(of: event.modifierFlags),
            for: shortcut.shortcut,
        ) {
            step(direction)
        }
        return true
    }

    /// Centres the strip on the screen with the mouse, as wide as its
    /// sessions need and no wider than that screen.
    private func place() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        strip.maxWidth = visible.width - 2 * Self.margin
        panel.setContentSize(content.fittingSize)
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
    }

    /// Tells VoiceOver which session is selected, since its cursor stays
    /// where it was while the strip steps.
    private func announce() {
        let switcher = strip.switcher
        let text = switcher.rows.isEmpty
            ? String(localized: "No sessions on this Mac.")
            : switcher.selected?.switcherCaption
        guard let text else { return }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    // MARK: - NSWindowDelegate

    /// A click anywhere else, or the panel or the command bar opening, takes
    /// the key and closes the strip with no jump.
    func windowDidResignKey(_: Notification) {
        close()
    }
}
