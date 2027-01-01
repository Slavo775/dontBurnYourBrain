import DontBurnCore
import Foundation

// The steps the panel, the menu and the command bar take most: a quick
// action and the start of a block.

extension Countdown {
    /// The timer's state, `.idle` when nothing runs or there is no store.
    var state: TimerState {
        panel?.state ?? .idle
    }

    /// Whether a store is open. Without one there is nothing to start.
    var hasStore: Bool {
        context != nil
    }

    /// Takes `action` now, on the running block or the break with nothing running.
    /// Only +15 leaves the question about time away waiting.
    func perform(_ action: QuickAction) {
        act("take a quick action", keepsTimeAway: action == .extend) { engine, now in
            try changeBreak(with: engine, at: now) { try action.perform(with: engine, idleBreak: &$0, at: now) }
        }
    }

    /// Starts a block for `workspace` now at its default length and rhythm.
    /// Whatever runs ends first, so this also switches, and it ends a break
    /// with nothing running, silently.
    func start(_ workspace: Workspace) {
        startBlock { try $0.start(workspace, at: $1) }
    }

    /// Starts a block for `workspace` now, of `minutes`, following the preset with `presetID`,
    /// or no rhythm for `nil`, naming `project` and `issue`, or none for `nil`, with `note`,
    /// which each of its work entries takes. Otherwise as ``start(_:)``.
    func start(
        _ workspace: Workspace, minutes: Int, presetID: FocusPreset.ID?, project: Project? = nil, issue: Issue? = nil,
        note: String = "",
    ) {
        guard let context else { return }
        startBlock { engine, now in
            let rhythm = try PresetRoster(context: context).rhythm(ofPreset: presetID)
            try engine.start(
                workspace, minutes: minutes, project: project, issue: issue, rhythm: rhythm, note: note, at: now,
            )
        }
    }

    func startBlock(_ body: (TimerEngine, Date) throws -> Void) {
        act("start a block", body)
        // Its end is announced, so its start asks, never the launch.
        askPermissionInPanel()
    }

    /// Asks for the permission to notify only while the panel is open, whose line gives the reason,
    /// and not after a failed start, which announces nothing. A later start in the panel asks then.
    func askPermissionInPanel() {
        guard isPanelOpen, !lastStepFailed else { return }
        askPermission()
    }
}
