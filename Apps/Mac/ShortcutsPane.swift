import AppKit
import DontBurnCore
import SwiftUI

/// The Shortcuts tab: the command bar's and the session switcher's global
/// shortcuts, each of which can be switched off and changed. A problem the
/// system reported shows in one line. Without a store there is no command bar,
/// so its section says so.
struct ShortcutsPane: View {
    /// The command bar's shortcut, or `nil` without a store, when there is no bar.
    let commandBar: ShortcutSetting?
    let switcher: ShortcutSetting

    @Environment(\.storeProblem) private var storeProblem

    var body: some View {
        Form {
            if let commandBar {
                ShortcutSection(
                    setting: commandBar, title: "Command bar", toggle: "Open the command bar with a shortcut",
                    recorder: "Command bar shortcut",
                    hint: "If the shortcut doesn't open the bar, another app may use it.",
                )
            } else {
                // What follows from the problem stands where the other section has its hint.
                Section {
                    Label(storeProblem.title, systemImage: "exclamationmark.triangle")
                } header: {
                    Text("Command bar")
                } footer: {
                    Text("The command bar can't be used right now.")
                        .foregroundStyle(.secondary)
                }
            }
            ShortcutSection(
                setting: switcher, title: "Session switcher", toggle: "Switch between sessions with a shortcut",
                recorder: "Session switcher shortcut",
                hint: "If the shortcut doesn't open the switcher, another app may use it.",
            )
        }
        .formStyle(.grouped)
    }
}

/// One global shortcut's section: its switch, its recorder, what the system
/// refused, and a hint that is always there.
private struct ShortcutSection: View {
    @Bindable var setting: ShortcutSetting
    let title: LocalizedStringKey
    let toggle: LocalizedStringKey
    /// What VoiceOver calls the recorder, so the two can be told apart.
    let recorder: LocalizedStringKey
    let hint: LocalizedStringKey

    var body: some View {
        Section {
            Toggle(toggle, isOn: $setting.isOn)
                // Named by hand, as the other switches are, so VoiceOver reads it.
                .accessibilityLabel(toggle)
            // Also while off, so new keys can be chosen before anything is registered.
            LabeledContent("Shortcut") {
                ShortcutRecorder(shortcut: setting, label: recorder)
            }
            if let problem = setting.problem {
                Label(problem.message, systemImage: "exclamationmark.triangle")
            }
        } header: {
            Text(title)
        } footer: {
            Text(hint)
                .foregroundStyle(.secondary)
        }
    }
}

/// A button that shows the shortcut. After a click, and only while its window
/// is the key window, it takes the next keys pressed in that window as the
/// new shortcut, or Escape to keep the old one. Keys without ⌘, ⌃ or ⌥, apps'
/// ⌘ commands and the app's other global shortcut are refused with their
/// reason. Recording stops when the window is no longer the key window, and
/// when the other recorder starts.
private struct ShortcutRecorder: View {
    let shortcut: ShortcutSetting
    let label: LocalizedStringKey
    @State private var monitor: Any?
    @State private var refusal: Refusal?
    @Environment(\.controlActiveState) private var activeState

    private enum Refusal {
        case noModifier, appCommand
        case usedBy(ShortcutSetting.Kind)
    }

    var body: some View {
        HStack {
            switch refusal {
            case .noModifier:
                Text("Use ⌘, ⌃ or ⌥ with the key")
                    .foregroundStyle(.secondary)
            case .appCommand:
                Text("Apps use ⌘ with this key. Add ⌃ or ⌥")
                    .foregroundStyle(.secondary)
            case let .usedBy(kind):
                Text(HotKeyProblem.usedBy(kind).message)
                    .foregroundStyle(.secondary)
            case nil:
                EmptyView()
            }
            let shown = shortcut.isRecording ? String(localized: "Type the shortcut") : shortcut.shortcut.displayName
            Button {
                if shortcut.isRecording {
                    stop()
                } else {
                    start()
                }
            } label: {
                Text(shown)
                    .frame(minWidth: 120)
            }
            .accessibilityLabel(label)
            .accessibilityValue(shown)
        }
        .onDisappear { stop() }
        // Closing the window also takes its key state first.
        .onChange(of: activeState) {
            if activeState != .key {
                stop()
            }
        }
        // The other recorder started, which stops this one.
        .onChange(of: shortcut.isRecording) {
            if !shortcut.isRecording, monitor != nil {
                stop()
            }
        }
    }

    private func start() {
        guard activeState == .key else { return }
        refusal = nil
        // One recorder at a time, so a key never becomes both shortcuts.
        shortcut.other?.isRecording = false
        // The guard above makes the button's window the key window.
        let window = NSApp.keyWindow?.windowNumber
        shortcut.isRecording = true
        // Only this app's own keys, so no permission is needed.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = Int(event.keyCode), flags = event.modifierFlags
            let isTaken = MainActor.assumeIsolated {
                // Keys go to the key window, so only keys while its own window is key are the recorder's.
                guard window != nil, NSApp.keyWindow?.windowNumber == window else { return false }
                record(keyCode: keyCode, flags: flags)
                return true
            }
            // Every key in the recorder's window goes to it while it waits.
            return isTaken ? nil : event
        }
    }

    private func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        shortcut.isRecording = false
    }

    /// Does with the key what ``DontBurnCore/GlobalShortcut/recording(keyCode:modifiers:besides:)`` says.
    private func record(keyCode: Int, flags: NSEvent.ModifierFlags) {
        let other = shortcut.other
        let modifiers = GlobalShortcut.modifiers(of: flags)
        switch GlobalShortcut.recording(keyCode: keyCode, modifiers: modifiers, besides: other?.shortcut) {
        case .cancel:
            refusal = nil
            stop()
        case let .record(new):
            refusal = nil
            shortcut.shortcut = new
            stop()
        case .refuseNoModifier: refusal = .noModifier
        case .refuseAppCommand: refusal = .appCommand
        case .refuseOther: refusal = other.map { .usedBy($0.kind) }
        }
    }
}

#if DEBUG
extension ShortcutSetting {
    /// A setting of `kind` in memory, whose hot key registers nothing, so a
    /// preview never takes a shortcut.
    static func preview(_ kind: Kind) -> ShortcutSetting {
        ShortcutSetting(kind: kind, defaults: nil, isOnByDefault: true, hotKey: PreviewHotKey())
    }
}

#Preview {
    ShortcutsPane(commandBar: .preview(.commandBar), switcher: .preview(.sessionSwitcher))
        .frame(width: 760, height: 470)
}

#Preview("No store") {
    ShortcutsPane(commandBar: nil, switcher: .preview(.sessionSwitcher))
        .frame(width: 760, height: 470)
}

/// A hot key that registers nothing.
@MainActor
private final class PreviewHotKey: HotKeyRegistering {
    func register(_: GlobalShortcut, onPress _: @escaping @MainActor () -> Void) throws(HotKeyProblem) {}
    func unregister() {}
}
#endif
