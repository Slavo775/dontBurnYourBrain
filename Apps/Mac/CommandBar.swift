import AppKit
import DontBurnCore
import SwiftUI

/// What the open command bar holds: the typed text, the results it gives,
/// and which one Return takes.
@MainActor
@Observable
final class CommandBarModel {
    /// The typed text. A change selects the first result again.
    var text = "" {
        didSet {
            if text != oldValue {
                selection = 0
                failedSelection = nil
                confirming = nil
            }
        }
    }

    /// The start that asked once, its workspace off, and that the next
    /// Return on it takes, or `nil`.
    var confirming: Int?

    /// The result Return takes, counted from 0.
    private(set) var selection = 0

    /// The result that was taken but that the timer refused, or `nil`.
    var failedSelection: Int?

    let countdown: Countdown

    init(countdown: Countdown) {
        self.countdown = countdown
    }

    /// The rows for the typed text, with the timer, today's time off and the
    /// plan as they are now: a day off first, then the planned block, which
    /// shows with the field empty while one is due, then the commands, with
    /// the starts on own tasks put in, see
    /// ``DontBurnCore/BarCommand/addingTaskStarts(for:in:to:dayOff:)``.
    var results: [BarResult] {
        let commands = BarCommand.commands(for: text, in: countdown.workspaces).flatMap {
            $0.results(
                in: countdown.state,
                dueBreakMinutes: countdown.panel?.dueBreakMinutes,
                lastBreakMinutes: countdown.breakMinutes,
                dayOff: countdown.dayOff,
            )
        }
        return BarCommand.dayOffResults(for: text, in: countdown.workspaces, dayOff: countdown.dayOff)
            + BarCommand.planResults(for: text, plan: countdown.plan, dayOff: countdown.dayOff)
            + BarCommand.addingTaskStarts(
                for: text, in: countdown.workspaces, to: commands, dayOff: countdown.dayOff,
            )
    }

    /// The result ⌘ Return takes, as ``BarCommand/commandReturnRow(in:selected:)`` says.
    var commandReturnSelection: Int {
        BarCommand.commandReturnRow(in: results, selected: selection)
    }

    /// The workspaces that 1 to 3 start with the field empty, in their order.
    var quickStarts: ArraySlice<Workspace> {
        countdown.workspaces.prefix(WorkspaceRoster.menuStartCount)
    }

    /// Empties the field for the next opening.
    func clear() {
        text = ""
        selection = 0
        failedSelection = nil
        confirming = nil
    }

    /// Puts the name of `workspace`, which is off, in the field, and selects
    /// its start as asked once, so the next Return starts it anyway.
    func confirm(_ workspace: Workspace) {
        text = workspace.name
        confirming = results.firstIndex { $0.timeOff != nil && $0.action.startedWorkspace?.id == workspace.id }
        selection = confirming ?? 0
    }

    /// Moves the selection by `step` rows, within the results.
    func moveSelection(by step: Int) {
        selection = min(max(selection + step, 0), max(results.count - 1, 0))
    }
}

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

    /// A bar over `countdown`, opened by `shortcut`, which it registers now
    /// when it is on.
    init(countdown: Countdown, shortcut: ShortcutSetting) {
        self.countdown = countdown
        self.shortcut = shortcut
        model = CommandBarModel(countdown: countdown)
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

    /// Escape closes, ↑ and ↓ move the selection, and Return or the keypad's
    /// Enter takes it. With ⌘, a start on a typed key starts without it, see
    /// ``CommandBarModel/commandReturnSelection``. With the field empty, 1 to 3
    /// start the first three workspaces at once, or ask first for one that
    /// is off, see ``CommandBarModel/confirm(_:)``. Every other key types.
    /// Returns whether the key was used.
    ///
    /// A held key acts once, as in the panel. While an input method is still
    /// composing, every key is its own.
    private func handleKey(_ event: NSEvent) -> Bool {
        if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true {
            return false
        }
        switch event.keyCode {
        case 53:
            close()
        case 126:
            model.moveSelection(by: -1)
        case 125:
            model.moveSelection(by: 1)
        case 36, 76:
            if !event.isARepeat {
                take(event.modifierFlags.contains(.command) ? model.commandReturnSelection : model.selection)
            }
        default:
            return startQuick(event)
        }
        return true
    }

    /// 1 to 3 with the field empty and no ⌘, ⌃ or ⌥.
    private func startQuick(_ event: NSEvent) -> Bool {
        guard model.text.isEmpty, event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
              let key = event.characters.flatMap({ Int($0) }), model.quickStarts.indices.contains(key - 1)
        else { return false }
        let workspace = model.quickStarts[key - 1]
        if event.isARepeat {
            return true
        }
        if countdown.dayOff.off(workspace.id)?.asksBeforeStart == true {
            model.confirm(workspace)
        } else {
            countdown.start(workspace)
            if !countdown.lastStepFailed {
                close()
            }
        }
        return true
    }

    /// Takes the result at `index`. One that is refused stays, with its
    /// reason. A start for a workspace that is off asks once first: it is
    /// taken on the second Return, and marks the time off worked anyway.
    private func take(_ index: Int) {
        guard model.results.indices.contains(index) else { return }
        let result = model.results[index]
        guard result.refusal == nil else { return }
        if result.timeOff != nil, let workspace = result.action.startedWorkspace {
            guard model.confirming == index else {
                model.confirming = index
                return
            }
            countdown.workAnyway(byStarting: workspace)
        }
        if countdown.take(result.action) {
            close()
        } else {
            model.failedSelection = index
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

extension BarAction {
    /// The workspace a start starts, or `nil` for any other action.
    var startedWorkspace: Workspace? {
        switch self {
        case let .start(workspace, _, _), let .startWithoutIssue(workspace, _): workspace
        case let .startPlanned(block): block.workspace
        default: nil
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
