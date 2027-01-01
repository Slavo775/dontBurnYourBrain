import AppKit
import DontBurnCore
import SwiftUI

/// The right-click menu: the timer's actions while a block or a break runs,
/// or "Take a break" while nothing runs, then the first three workspaces to
/// start and "Day off", then Focus for a waiting session, the command bar,
/// the window, Settings, the owner's other tools and Quit. A start for a workspace that is off is a
/// submenu that says how, with "Start anyway", so it asks once.
struct StatusItemMenu: View {
    let countdown: Countdown
    let needsYou: NeedsYou
    /// The command bar, or `nil` without a store, which leaves its item out.
    let commandBar: CommandBarController?
    /// Commands from outside, which the menu names while they are on.
    let outsideCommands: OutsideCommands
    /// The Settings window's navigation, to open it where their switch is.
    let settings: SettingsNavigation
    /// The owner's other tools, of which only those on this Mac show.
    let tools: OtherTools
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
                if let off = countdown.dayOff.off(workspace.id), off.asksBeforeStart {
                    Menu("Start \(workspace.name.shownName) for \(blockLength(workspace.defaultBlockMinutes))") {
                        Section(outOfOfficeText(off)) {
                            Button("Start anyway") {
                                countdown.workAnyway(byStarting: workspace)
                                countdown.start(workspace)
                            }
                        }
                    }
                } else {
                    Button("Start \(workspace.name.shownName) for \(blockLength(workspace.defaultBlockMinutes))") {
                        countdown.start(workspace)
                    }
                }
            }
            DayOffMenu(countdown: countdown)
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
        if outsideCommands.isOn {
            // Another program of his can turn the switch on, so it is seen here as long as it is.
            OpenSettingsButton(title: "Commands from outside are on", link: (.general, settings))
        }
        OpenSettingsButton()
        if !tools.here.isEmpty {
            Divider()
            OtherToolButtons(tools: tools)
        }
        Divider()
        Button("Quit \(Bundle.main.displayName)") {
            // AppKit refuses to quit while a sheet is open, such as a block's or an entry's form.
            // Quit leaves an unsaved form as it leaves the window, so a sheet no longer holds it.
            for sheet in NSApplication.shared.windows.compactMap(\.attachedSheet) {
                sheet.preventsApplicationTerminationWhenModal = false
            }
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

/// "Day off", a submenu that takes today off by hand, for every workspace or
/// for one, or takes it back, as the command bar's `off` does. A workspace
/// that is off all day for another reason has its row, which cannot be taken.
private struct DayOffMenu: View {
    let countdown: Countdown

    var body: some View {
        Menu("Day off") {
            row(for: nil)
            Divider()
            ForEach(countdown.workspaces) { workspace in
                row(for: workspace)
            }
        }
    }

    private func row(for workspace: Workspace?) -> some View {
        let result = countdown.dayOff.dayOffResult(for: workspace)
        return Button(dayOffTitle(result.action) ?? "") {
            _ = countdown.take(result.action)
        }
        .disabled(result.refusal != nil)
    }
}
