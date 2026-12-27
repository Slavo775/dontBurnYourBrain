import AppKit
import DontBurnCore
import SwiftUI

/// The command bar: a borderless, non-activating panel in the middle of the
/// screen with the mouse, opened by the global shortcut or from the menu.
///
/// It becomes key so the field takes typing at once, without bringing the
/// app forward, so when it closes the keys go back to the app the owner was
/// in. It closes on Escape, on the shortcut, when it loses focus, and after
/// an action was taken. Opening it takes the focus from the compact panel,
/// which then closes, and the other way round.
@MainActor
final class CommandBarController: NSObject, NSWindowDelegate {
    /// The global shortcut that opens and closes the bar.
    let shortcut: ShortcutSetting

    private let countdown: Countdown
    private let model: CommandBarModel
    /// The bar's view, kept while it is closed, so its field is there to take the focus when it opens.
    private lazy var content = NSHostingView(rootView: CommandBarView(model: model) { [weak self] in self?.take($0) })
    /// Where the bar's top edge stays while its results grow and shrink.
    private var top: CGFloat = 0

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
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        return panel
    }()

    /// A bar over `countdown`, with the open tasks of `trackers`, opened by
    /// `shortcut`, which it registers now when it is on.
    init(countdown: Countdown, trackers: TrackerConnections?, shortcut: ShortcutSetting) {
        self.countdown = countdown
        self.shortcut = shortcut
        model = CommandBarModel(countdown: countdown, trackers: trackers)
        super.init()
        shortcut.onPress = { [weak self] in self?.toggle() }
        shortcut.apply()
    }

    /// Opens the bar, or closes it when it is open.
    func toggle() {
        if panel.isVisible {
            close()
        } else {
            open()
        }
    }

    /// Opens the bar once the menu that asks for it has closed. A menu
    /// still tracking takes the focus back when it closes, and the bar,
    /// which closes when it loses focus, would close with it.
    func openAfterMenu() {
        perform(#selector(openFromMenu), with: nil, afterDelay: 0)
    }

    @objc private func openFromMenu() {
        open()
    }

    /// Opens the bar with an empty field, ready for typing.
    func open() {
        // Settle first, so the results fit the timer now.
        countdown.reschedule()
        model.clear()
        // The bar never waits for it: the tasks it has show at once, and new ones as they come.
        Task { await model.readOpenIssues() }
        panel.setContentSize(content.fittingSize)
        place()
        panel.makeKeyAndOrderFront(nil)
        // At once, so the first letters typed right after the shortcut reach
        // the field. SwiftUI's focus would come a pass later and lose them.
        content.layoutSubtreeIfNeeded()
        if let field = content.firstTextField() {
            panel.makeFirstResponder(field)
        }
    }

    private func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    /// Centres the bar on the screen with the mouse, its top a fifth of the way down, as Spotlight sits.
    private func place() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        top = visible.maxY - visible.height / 5
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: top - size.height))
    }

    /// The bar's keys, as ``CommandBarModel/press(_:isComposing:)`` says.
    /// Returns whether the key was used.
    private func handleKey(_ event: NSEvent) -> Bool {
        switch model.press(PressedKey(event), isComposing: panel.isComposing) {
        case .used: break
        case .close: close()
        case let .take(index): take(index)
        case let .start(workspace):
            countdown.start(workspace)
            if !countdown.lastStepFailed {
                close()
            }
        case .passOn: return false
        }
        return true
    }

    /// Takes the result at `index`, as ``CommandBarModel/take(_:with:)``
    /// says, and closes the bar once it was taken.
    private func take(_ index: Int) {
        if model.take(index, with: { countdown.take($0) }) {
            close()
        }
    }

    // MARK: - NSWindowDelegate

    /// A click anywhere else, in this app or another, takes the key and closes the bar.
    func windowDidResignKey(_: Notification) {
        close()
    }

    func windowDidResize(_: Notification) {
        // The bar grows downwards as results come and go.
        guard panel.isVisible else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
        panel.invalidateShadow()
    }
}

extension Countdown {
    /// Takes `action` now, as the panel's buttons do, and returns whether it
    /// was taken. The command bar and commands from outside take their rows this way.
    func take(_ action: BarAction) -> Bool {
        switch action {
        case let .start(workspace, minutes, issue):
            // A refused key is never taken, so a start names its issue's project and issue, or neither.
            let named = issue?.named
            start(workspace, minutes: minutes, presetID: workspace.focusPreset?.id, project: named?.project,
                  issue: named?.issue)
        case let .startWithoutIssue(workspace, minutes):
            start(workspace, minutes: minutes, presetID: workspace.focusPreset?.id)
        case .pause, .resume: perform(.pauseOrResume)
        case let .startBreak(minutes): startBreak(minutes: minutes)
        case let .plannedBreak(minutes): startPlannedBreak(minutes: minutes)
        case .endBreak: perform(.breakOrEndBreak)
        case .extend: perform(.extend)
        case .endBlock: endBlock()
        case .takeDayOff, .takeBackDayOff: return changeDayOff(by: action)
        case let .startPlanned(block): start(planned: block)
        }
        return !lastStepFailed
    }

    /// Takes a day off by hand, or takes one back, and returns whether it changed.
    private func changeDayOff(by action: BarAction) -> Bool {
        switch action {
        case let .takeDayOff(workspace): takeDayOff(for: workspace)
        case let .takeBackDayOff(workspace): takeBackDayOff(for: workspace)
        default: false
        }
    }
}

private extension NSView {
    /// The first editable text field among the subviews, depth first.
    func firstTextField() -> NSTextField? {
        for view in subviews {
            if let field = view as? NSTextField, field.isEditable {
                return field
            }
            if let field = view.firstTextField() {
                return field
            }
        }
        return nil
    }
}
