import DontBurnCore
import SwiftUI

#if DEBUG
extension OutsideCommands {
    /// Commands over no store, switched off, kept in memory, for previews.
    static var preview: OutsideCommands {
        OutsideCommands(countdown: Countdown(container: nil, fixedTime: .now), defaults: nil)
    }
}
#endif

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

#if DEBUG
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
#endif
