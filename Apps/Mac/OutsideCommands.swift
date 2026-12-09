import DontBurnCore
import Foundation
import os
import SwiftUI

/// Commands from outside: the hook tool's `run` and `status` commands, which
/// the app takes only while the owner has switched them on in Settings, General.
///
/// The switch is kept in the app's own defaults as `outsideCommands.on`, off
/// until he turns it on, or in memory only without them, as for the sample
/// data. A command is taken as the command bar takes it, and shows a
/// notification of what it did when notifications are allowed. Without the
/// permission it still acts, and the terminal says what it did. The rules and
/// the terminal's lines are ``DontBurnCore/OutsideCommand``'s.
@MainActor
@Observable
final class OutsideCommands {
    static let isOnKey = "outsideCommands.on"

    /// Whether commands from outside are taken.
    var isOn: Bool {
        didSet { defaults?.set(isOn, forKey: Self.isOnKey) }
    }

    @ObservationIgnored private let countdown: Countdown
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "commands")

    /// Commands taken on `countdown`, with the switch kept in `defaults`, or
    /// in memory when it is `nil`.
    init(countdown: Countdown, defaults: UserDefaults?) {
        self.countdown = countdown
        self.defaults = defaults
        isOn = defaults?.bool(forKey: Self.isOnKey) ?? false
    }

    /// The answer to the hook tool's `message`, once the command it holds was
    /// taken or refused.
    func answer(_ message: Data) -> Data {
        let answer: OutsideAnswer
        do throws(OutsideRefusal) {
            answer = try OutsideAnswer(text: take(OutsideCommand.request(in: message, isOn: isOn)))
        } catch {
            answer = OutsideAnswer(refusal: error)
        }
        // Never the text: workspace names and issue keys are the owner's.
        log.info("\(answer.isRefused ? "Refused" : "Took", privacy: .public) a request from outside")
        return answer.message
    }

    /// Takes `request` and returns what the terminal prints, or throws why it is refused.
    private func take(_ request: OutsideRequest) throws(OutsideRefusal) -> String {
        // Settled first, so the command meets the timer as it is now.
        countdown.reschedule()
        switch request {
        case .status:
            return OutsideCommand.statusText(of: countdown.panel)
        case let .run(text):
            let action = try OutsideCommand.action(
                for: text, in: countdown.state, workspaces: countdown.workspaces,
                dueBreakMinutes: countdown.panel?.dueBreakMinutes, lastBreakMinutes: countdown.breakMinutes,
                dayOff: countdown.dayOff,
            )
            // Without a store the countdown takes nothing, and says nothing failed.
            guard countdown.hasStore, countdown.take(action) else { throw .failed }
            countdown.alerts?.notifyCommand(action.doneTitle)
            return OutsideCommand.doneText(for: action)
        }
    }
}

extension OutsideCommands {
    /// Commands over no store, switched off, kept in memory, for previews.
    static var preview: OutsideCommands {
        OutsideCommands(countdown: Countdown(container: nil, fixedTime: .now), defaults: nil)
    }
}

/// The switch for commands from outside, why it asks to notify, and while it
/// is on, the text for the owner's assistants to copy.
struct OutsideCommandsSection: View {
    @Bindable var commands: OutsideCommands
    /// The text for the assistants, or `nil` when the hook tool cannot be named, as for a translocated copy.
    let instruction: OutsideCommandInstruction?
    let alerts: AlertCenter?

    var body: some View {
        Section {
            Toggle("Commands from outside", isOn: $commands.isOn)
                // Named by hand, as the other switches are, so VoiceOver reads it.
                .accessibilityLabel("Commands from outside")
                .onChange(of: commands.isOn) { _, isOn in
                    // Each command shows a notification, so switching them on asks, while it was never answered.
                    if isOn {
                        alerts?.askPermissionIfUndetermined()
                    }
                }
            Text("""
            Lets an assistant start a block or a break with a terminal command. \
            Each command shows a notification of what it did.
            """)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if commands.isOn, let instruction {
                Text("""
                Paste this into your assistant's instructions, so it knows which command to use for which \
                request. It holds this Mac's path, so keep it out of shared files.
                """)
                .fixedSize(horizontal: false, vertical: true)
                CopyableLines(text: instruction.text, copyLabel: "Copy the text for your assistant")
            }
        }
    }
}

private extension BarAction {
    /// The notification's title once the action was taken, such as "Started Acme for 2 h".
    var doneTitle: String {
        switch self {
        case let .start(workspace, minutes, .key(key, _)?):
            String(localized: "Started \(workspace.name.shownName) for \(blockLength(minutes)) on \(key)")
        case let .start(workspace, minutes, _), let .startWithoutIssue(workspace, minutes):
            String(localized: "Started \(workspace.name.shownName) for \(blockLength(minutes))")
        case .pause: String(localized: "Paused the block")
        case .resume: String(localized: "Resumed the block")
        case let .startBreak(minutes), let .plannedBreak(minutes):
            String(localized: "Started a \(blockLength(minutes)) break")
        case .endBreak: String(localized: "Ended the break")
        case .extend: String(localized: "Added 15 minutes")
        case .endBlock: String(localized: "Ended the block")
        // Never taken from outside, see OutsideCommand.isAllowed(_:).
        case .takeDayOff, .takeBackDayOff: dayOffTitle(self) ?? ""
        case .startPlanned: String(localized: "Started the planned block")
        }
    }
}

#Preview("Switched on") {
    let commands = OutsideCommands.preview
    commands.isOn = true
    return Form {
        OutsideCommandsSection(
            commands: commands,
            instruction: HookSetup.sample.commandInstruction,
            alerts: nil,
        )
    }
    .formStyle(.grouped)
}
