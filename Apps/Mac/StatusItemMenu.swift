import AppKit
import DontBurnCore
import SwiftUI

/// The right-click menu: the timer's actions while a block or a break runs,
/// or "Take a break" while nothing runs, then the first three workspaces to
/// start, then Focus for a waiting session, the command bar, the window,
/// Settings and Quit.
struct StatusItemMenu: View {
    let countdown: Countdown
    let needsYou: NeedsYou
    /// The command bar, or `nil` without a store, which leaves its item out.
    let commandBar: CommandBarController?
    let openWindow: () -> Void

    var body: some View {
        let state = countdown.state
        if state != .idle {
            if QuickAction.pauseOrResume.isAvailable(in: state) {
                Button(state == .paused ? "Resume" : "Pause") {
                    countdown.perform(.pauseOrResume)
                }
            }
            if state.isBreak {
                Button("End break") {
                    countdown.perform(.breakOrEndBreak)
                }
            } else {
                BreakLengthMenu(countdown: countdown)
                    .disabled(!QuickAction.canStartBreak(in: state))
            }
            Button("Add 15 minutes") {
                countdown.perform(.extend)
            }
            if state.hasBlock {
                Button("End block") {
                    countdown.endBlock()
                }
            }
            Divider()
        } else if countdown.hasStore {
            BreakLengthMenu(countdown: countdown)
            Divider()
        }
        let starts = countdown.workspaces.prefix(WorkspaceRoster.menuStartCount)
        if !starts.isEmpty {
            // While a block runs, a start acts as a switch.
            ForEach(starts) { workspace in
                Button("Start \(workspace.name.shownName) for \(blockLength(workspace.defaultBlockMinutes))") {
                    countdown.start(workspace)
                }
            }
            Divider()
        }
        // The oldest waiting session that has Focus, as the Needs you group lists it.
        if let waiting = needsYou.rows.first(where: \.canFocus) {
            Button("Focus the waiting session") { needsYou.focus(waiting.id) }
        }
        if let commandBar {
            Button("Open the command bar") { commandBar.openAfterMenu() }
                // Its keys show only while the system holds them for the app.
                .keyboardShortcut(commandBar.shortcut.registered?.keyboardShortcut)
        }
        Button("Open the window", action: openWindow)
            .keyboardShortcut("o")
        OpenSettingsButton()
        Divider()
        Button("Quit \(Bundle.main.displayName)") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

/// "Take a break", a submenu with the break's lengths.
private struct BreakLengthMenu: View {
    let countdown: Countdown

    var body: some View {
        Menu("Take a break") {
            ForEach(TimerEngine.breakLengthChoices, id: \.self) { minutes in
                Button("\(minutes) min") {
                    countdown.startBreak(minutes: minutes)
                }
            }
        }
    }
}
