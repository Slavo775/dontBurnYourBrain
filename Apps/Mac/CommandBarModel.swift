import DontBurnCore
import Foundation
import Observation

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
    /// The trackers, whose open tasks the bar offers, or `nil` for none.
    private let trackers: TrackerConnections?

    init(countdown: Countdown, trackers: TrackerConnections? = nil) {
        self.countdown = countdown
        self.trackers = trackers
    }

    /// Reads the open tasks of the trackers again, when something changed
    /// there. Once for each opening, never while he types.
    func readOpenIssues() async {
        guard let context = countdown.context else { return }
        await trackers?.readOpenIssues(in: context)
    }

    /// The rows for the typed text, with the timer, today's time off and the
    /// plan as they are now: a day off first, then the planned block, which
    /// shows with the field empty while one is due, then the commands, with
    /// the starts on tasks put in, see
    /// ``DontBurnCore/BarCommand/addingTaskStarts(for:in:open:to:dayOff:)``.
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
                for: text, in: countdown.workspaces, open: trackers?.openIssues.entries ?? [], to: commands,
                dayOff: countdown.dayOff,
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

// MARK: - Keys and taking a result

extension CommandBarModel {
    /// What a key did in the bar, and what is left for the bar to do.
    enum KeyOutcome: Equatable {
        /// The key was the bar's, and nothing is left to do.
        case used
        /// Closes the bar.
        case close
        /// Takes the result at `index`, see ``take(_:with:)``.
        case take(Int)
        /// Starts `workspace` at its defaults, and closes the bar unless the timer refused.
        case start(Workspace)
        /// Passes the key on, to the field.
        case passOn
    }

    /// Presses `key` in the bar, while an input method `isComposing` text in
    /// the field or not, and returns what is left to do.
    ///
    /// Escape closes, ↑ and ↓ move the selection, on each repeat too, and
    /// Return or the keypad's Enter takes it, once while it is held. With ⌘,
    /// a start on a typed key starts without it, see ``commandReturnSelection``.
    /// With the field empty, 1 to 3 without ⌘, ⌃ or ⌥ start the first three
    /// workspaces at once, or ask first for one that is off, see
    /// ``confirm(_:)``, once while held. Every other key types. While an
    /// input method is still composing, every key is its own.
    func press(_ key: PressedKey, isComposing: Bool) -> KeyOutcome {
        guard !isComposing else { return .passOn }
        switch key.keyCode {
        case 53:
            return .close
        // ↑
        case 126:
            moveSelection(by: -1)
            return .used
        // ↓
        case 125:
            moveSelection(by: 1)
            return .used
        case 36, 76:
            guard !key.isRepeat else { return .used }
            return .take(key.modifiers.contains(.command) ? commandReturnSelection : selection)
        default:
            return pressQuickStart(key)
        }
    }

    /// 1 to 3 with the field empty and no ⌘, ⌃ or ⌥.
    private func pressQuickStart(_ key: PressedKey) -> KeyOutcome {
        guard text.isEmpty, key.modifiers.isDisjoint(with: [.command, .control, .option]),
              let number = Int(key.characters), quickStarts.indices.contains(number - 1)
        else { return .passOn }
        let workspace = quickStarts[number - 1]
        if key.isRepeat {
            return .used
        }
        guard countdown.dayOff.off(workspace.id)?.asksBeforeStart == true else { return .start(workspace) }
        confirm(workspace)
        return .used
    }

    /// Takes the result at `index` with `perform`, as Return or a click
    /// does, and returns whether it was taken. There may be none, and one
    /// that is refused stays, with its reason. A start for a workspace that
    /// is off asks once first: it is taken the next time, and marks the time
    /// off worked anyway. One that `perform` refuses stays, as ``failedSelection``.
    func take(_ index: Int, with perform: (BarAction) -> Bool) -> Bool {
        guard results.indices.contains(index) else { return false }
        let result = results[index]
        guard result.refusal == nil else { return false }
        if result.timeOff != nil, let workspace = result.action.startedWorkspace {
            guard confirming == index else {
                confirming = index
                return false
            }
            countdown.workAnyway(byStarting: workspace)
        }
        guard perform(result.action) else {
            failedSelection = index
            return false
        }
        return true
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
