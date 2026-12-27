import DontBurnCore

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
