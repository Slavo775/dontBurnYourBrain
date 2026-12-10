import AppKit
import DontBurnCore
import SwiftUI

/// The menu bar item: a click toggles the panel under it, compact or
/// expanded, a right-click or a Control-click opens the menu.
///
/// `MenuBarExtra` offers one or the other, so the item is an `NSStatusItem`.
/// The panel is a borderless, non-activating `NSPanel`: it becomes key so its
/// keys work at once, without making the app frontmost, and it can have the
/// panel's own background and corners, which an `NSPopover` cannot.
@MainActor
final class StatusItemController: NSObject, NSWindowDelegate {
    private let countdown: Countdown
    let sessions: SessionColumn
    private let needsYou: NeedsYou
    private let mainWindow: MainWindowController
    private let settings: SettingsNavigation
    /// The command bar, whose shortcut Settings shares, or `nil` without a store.
    let commandBar: CommandBarController?
    /// The Mac's calendars and today's meetings, which the panel shows and
    /// Settings shares, or `nil` without a local store.
    let calendars: CalendarConnection?
    private let navigation = PanelNavigation()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    /// What the item's image shows: the label and the number of waiting sessions.
    private var shown: (label: MenuBarLabel, needsYou: Int)?
    /// Whether the next resize, the one that widens or collapses the panel, fits it to its content.
    private var fitsOnResize = false
    /// Whether the panel opened since the last Focus started.
    private var openedSinceFocusStart = false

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
        panel.contentView = NSHostingView(rootView: PanelView(
            countdown: countdown, sessions: sessions, needsYou: needsYou, navigation: navigation, settings: settings,
            calendars: calendars,
        ) { [weak self] in self?.openWindow() })
        panel.delegate = self
        // The sessions' issue keys first: ⌥⌘1 to ⌥⌘9, and every key while a picker is open. Then every key while
        // the block's or the custom block's issue picker shows or the question before a start, and the plan's Return.
        panel.onKey = { [weak self] event in
            guard let self else { return false }
            return sessions.handleIssueKey(event) ?? navigation.handleIssueKey(event)
                ?? navigation.handleStartKey(event, with: countdown) ?? handleKey(event)
        }
        return panel
    }()

    private lazy var menu = NSHostingMenu(
        rootView: StatusItemMenu(countdown: countdown, needsYou: needsYou, commandBar: commandBar) { [weak self] in
            self?.mainWindow.show()
        },
    )

    init(
        countdown: Countdown, sessions: SessionColumn, mainWindow: MainWindowController, settings: SettingsNavigation,
        commandBar: CommandBarController?, calendars: CalendarConnection?,
    ) {
        self.countdown = countdown
        self.sessions = sessions
        needsYou = NeedsYou(column: sessions, alerts: countdown.alerts)
        self.mainWindow = mainWindow
        self.settings = settings
        self.commandBar = commandBar
        self.calendars = calendars
        super.init()
        navigation.onExpandedChange = { [weak self] in
            self?.updateSessions()
            self?.fitsOnResize = true
        }
        closePanelAfterFocus()
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            // On the cell: the element the menu bar shows for the item reads the cell's actions, not the button's.
            button.cell?.setAccessibilityCustomActions([NSAccessibilityCustomAction(
                name: String(localized: "Show menu"), target: self, selector: #selector(showMenuFromAccessibility),
            )])
        }
        show()
        countdown.onLabelChange = { [weak self] _ in self?.show() }
        // At once, not on the item's next tick.
        needsYou.onCountChange = { [weak self] in self?.show() }
        countdown.onTick = { [weak self] in self?.needsYou.lookWhileWaiting() }
        // The browser is in front now, and the panel would cover it.
        sessions.onOpenedAddress = { [weak self] in self?.closePanel() }
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            closePanel()
            showMenu()
        } else if panel.isVisible {
            closePanel()
        } else {
            openPanel()
        }
    }

    /// Opens the right-click menu for VoiceOver and other accessibility
    /// clients, whose `AXPress` on the item opens the panel instead.
    ///
    /// The menu tracks until it closes, so it opens from the run loop on its
    /// next pass, and the client's request returns at once. Not from the main
    /// queue: inside a main-queue block, the menu's nested run loop would hold
    /// every main-queue block and main-actor task back until the menu closes.
    /// While the menu is open, a request does nothing, and two requests before
    /// it opens open it once.
    @objc private func showMenuFromAccessibility() -> Bool {
        guard statusItem.menu == nil else { return false }
        closePanel()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(showMenu), object: nil)
        perform(#selector(showMenu), with: nil, afterDelay: 0)
        return true
    }

    @objc private func showMenu() {
        // Settle first, so the menu offers what fits the timer and the sessions now.
        countdown.reschedule()
        needsYou.look()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        // A menu left on the item would open on every left click too.
        statusItem.menu = nil
    }

    private func openPanel() {
        openedSinceFocusStart = true
        navigation.page = .main
        countdown.isPanelOpen = true
        // The strip names the projects as Settings has them now.
        needsYou.look(lookingUp: true)
        updateSessions()
        fitPanel()
        placePanel()
        panel.makeKeyAndOrderFront(nil)
        statusItem.button?.highlight(true)
    }

    private func closePanel() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        statusItem.button?.highlight(false)
        countdown.isPanelOpen = false
        updateSessions()
    }

    private func openWindow() {
        closePanel()
        mainWindow.show()
    }

    /// While a block runs: P pauses and resumes, B opens "Break for" while working, starts a planned
    /// break that is due and ends a break, + adds 15 minutes, S switches and E ends the block. On a
    /// break with nothing running, B ends it, + lengthens it and S switches. In a list of workspaces,
    /// 1 to 9 start the workspace on that key. With nothing running, B opens "Break for", and ⌘N the
    /// custom block form, where keys without ⌘, ⌃ or ⌥ do as ``BreakLengthKey`` and ``CustomBlockKey``
    /// say. Elsewhere Escape closes. ⌘O closes the panel and opens the window, and ⌘E widens and
    /// collapses the panel, on every page. In the wide panel, ⌘1 to ⌘9 focus the sessions in the order
    /// they are listed under the chosen chip. ⌥⌘1 to ⌥⌘9 and the keys of an open issue picker come
    /// first, see ``SessionColumn/handleIssueKey(_:)``. Returns whether the key was used.
    ///
    /// A held key acts once. Repeats would extend again and again, pause and
    /// resume into near-empty entries, or start block after block.
    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if modifiers.isEmpty, let used = handleFormKey(event) {
            return used
        }
        if event.keyCode == 53 {
            if navigation.page == .customBlock {
                navigation.page = .main
            } else {
                closePanel()
            }
            return true
        }
        let key = event.charactersIgnoringModifiers?.lowercased()
        if modifiers == .command, key == "n" {
            return openCustomBlock(event)
        }
        if modifiers == .command, key == "o" {
            if !event.isARepeat {
                openWindow()
            }
            return true
        }
        // With ⌘ alone, so not with ⇧ either.
        if modifiers == .command, key == "e", !event.modifierFlags.contains(.shift) {
            if !event.isARepeat {
                navigation.isExpanded.toggle()
            }
            return true
        }
        if modifiers == .command, navigation.isExpanded, focusSession(event) {
            return true
        }
        guard modifiers.isEmpty else { return false }
        return handlePlainKey(event)
    }

    /// A key without ⌘, ⌃ or ⌥, on the page the panel shows.
    private func handlePlainKey(_ event: NSEvent) -> Bool {
        let isIdle = countdown.panel == nil
        if isIdle, countdown.hasStore, event.characters?.lowercased() == "b" {
            if !event.isARepeat {
                navigation.page = .breakLength
            }
            return true
        }
        if isIdle || navigation.page == .switching {
            return quickStart(event)
        }
        return takeQuickAction(event)
    }

    /// ⌘N, only with nothing running, outside "Break for", and a workspace to start.
    private func openCustomBlock(_ event: NSEvent) -> Bool {
        guard countdown.panel == nil, ![.customBlock, .breakLength, .issue].contains(navigation.page),
              !countdown.workspaces.isEmpty
        else {
            return false
        }
        if !event.isARepeat {
            // On a day off it is "Start a block anyway".
            navigation.openCustomBlock(countdown.workspaces, anyway: countdown.dayOff.isQuiet)
        }
        return true
    }

    /// A key without ⌘, ⌃ or ⌥ in "Break for", or on the custom block form with nothing running, as
    /// ``CustomBlockKey`` says, or `nil` on another page.
    private func handleFormKey(_ event: NSEvent) -> Bool? {
        if navigation.page == .breakLength {
            return handleBreakLengthKey(event)
        }
        guard navigation.page == .customBlock, countdown.panel == nil else { return nil }
        switch CustomBlockKey(event).intent(isComposing: panel.isComposing, isRepeat: event.isARepeat) {
        case .start: navigation.startCustomBlock(with: countdown)
        case .goBack: navigation.page = .main
        case .held: break
        case .passOn: return false
        }
        return true
    }

    /// A key without ⌘, ⌃ or ⌥ in "Break for", as ``BreakLengthKey`` says. The note field has
    /// the focus while its field editor, a text view, is the panel's first responder.
    private func handleBreakLengthKey(_ event: NSEvent) -> Bool {
        switch BreakLengthKey(event).intent(
            isNoteFocused: panel.firstResponder is NSText, isComposing: panel.isComposing,
            isRepeat: event.isARepeat, preselected: countdown.breakMinutes,
        ) {
        case let .start(minutes): navigation.startBreak(minutes: minutes, with: countdown)
        case .leaveNote: panel.makeFirstResponder(nil)
        case .closePanel: closePanel()
        case .held: break
        case .passOn: return false
        }
        return true
    }

    /// 1 to 9, in a list of workspaces.
    private func quickStart(_ event: NSEvent) -> Bool {
        guard let key = event.characters.flatMap({ Int($0) }),
              let position = WorkspaceRoster.quickStartPosition(ofKey: key),
              countdown.workspaces.indices.contains(position)
        else { return false }
        if !event.isARepeat {
            navigation.start(countdown.workspaces[position], with: countdown)
        }
        return true
    }

    /// P, B, +, S and E, while a block or a break runs.
    private func takeQuickAction(_ event: NSEvent) -> Bool {
        guard let state = countdown.panel?.state, let key = event.characters?.lowercased(),
              ["p", "b", "+", "s", "e"].contains(key)
        else { return false }
        if !event.isARepeat {
            takeQuickAction(key, in: state)
        }
        return true
    }

    /// One of P, B, +, S and E in `state`. One the state does not offer does nothing.
    private func takeQuickAction(_ key: String, in state: TimerState) {
        let action: QuickAction
        switch key {
        case "p": action = .pauseOrResume
        case "b":
            navigation.takeBreak(with: countdown)
            return
        case "+": action = .extend
        case "s" where !countdown.workspaces.isEmpty:
            navigation.page = .switching
            return
        case "e" where state.hasBlock:
            countdown.endBlock()
            return
        default: return
        }
        if action.isAvailable(in: state) {
            countdown.perform(action)
        }
    }
}

// MARK: - NSWindowDelegate

extension StatusItemController {
    /// A click anywhere else, in this app or another, takes the key and closes the panel.
    func windowDidResignKey(_: Notification) {
        closePanel()
    }

    func windowDidResize(_: Notification) {
        // The panel grows downwards when its view changes, such as to "Switch
        // to", and keeps its place under the item when it widens.
        guard panel.isVisible else { return }
        // Once only, after the new width is laid out, so it cannot loop.
        if fitsOnResize {
            fitsOnResize = false
            fitPanel()
        }
        placePanel()
        panel.invalidateShadow()
    }
}

extension StatusItemController {
    /// The sounds and the notifications, or `nil` when the countdown is frozen.
    var alerts: AlertCenter? {
        countdown.alerts
    }
}

private extension StatusItemController {
    /// The sessions are looked at only while the panel shows them.
    func updateSessions() {
        sessions.isShown = countdown.isPanelOpen && navigation.isExpanded
    }

    /// Sizes the panel to its content. Widening only raises it to the wide
    /// panel's least height, so a taller left column, such as one with
    /// today's meetings, would run under the footer.
    func fitPanel() {
        if let content = panel.contentView {
            panel.setContentSize(content.fittingSize)
        }
    }

    /// Puts the panel's top edge just under the item, inside the screen.
    func placePanel() {
        guard let itemFrame = statusItem.button?.window?.frame else { return }
        let size = panel.frame.size
        let screen = statusItem.button?.window?.screen?.visibleFrame ?? itemFrame
        let margin: CGFloat = 8
        let left = min(max(itemFrame.minX, screen.minX + margin), screen.maxX - size.width - margin)
        let top = min(itemFrame.minY, screen.maxY) - 6
        panel.setFrameOrigin(NSPoint(x: left, y: top - size.height))
    }

    /// After a Focus brought a tab forward, closes the panel, which would
    /// cover the tab. A panel the user opened again while the Focus ran, as
    /// during Terminal's wait, stays open. Every Focus, from a row, the strip,
    /// ⌘1 to ⌘9, the menu, a notification or the switcher, runs through the column.
    func closePanelAfterFocus() {
        sessions.onFocusStart = { [weak self] in self?.openedSinceFocusStart = false }
        sessions.onFocused = { [weak self] in
            guard let self, !openedSinceFocusStart else { return }
            closePanel()
        }
    }

    /// Sets the item's image, only when the label or the number of waiting sessions changed.
    func show() {
        let label = countdown.label
        let count = needsYou.rows.count
        guard shown?.label != label || shown?.needsYou != count else { return }
        shown = (label, count)
        let image = MenuBarImage.image(for: label, needsYou: count)
        statusItem.button?.image = image
        statusItem.button?.setAccessibilityTitle(image.accessibilityDescription)
    }
}
