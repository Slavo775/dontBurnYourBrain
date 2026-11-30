import Carbon
import DontBurnCore
import Foundation
import os

/// Why a global shortcut was not registered. Nothing was taken.
enum HotKeyProblem: Error, Equatable {
    /// Another app holds it exclusively, such as the other build of this app.
    case inUse
    /// macOS keeps it for one of its own shortcuts, or refuses it.
    case notAllowed
    /// The app's other global shortcut has the same keys.
    case usedBy(ShortcutSetting.Kind)

    /// The one line Settings shows.
    var message: String {
        switch self {
        case .inUse: String(localized: "Another app already uses this shortcut.")
        case .notAllowed: String(localized: "macOS doesn't allow this shortcut.")
        case .usedBy(.commandBar): String(localized: "The command bar uses this shortcut.")
        case .usedBy(.sessionSwitcher): String(localized: "The session switcher uses this shortcut.")
        }
    }
}

/// Registers one global shortcut with the system and calls back when it is pressed.
@MainActor
protocol HotKeyRegistering: AnyObject {
    /// Registers `shortcut` in place of any registered before, and calls
    /// `onPress` on each press. Throws when the system refuses it, and then
    /// nothing is registered.
    func register(_ shortcut: GlobalShortcut, onPress: @escaping @MainActor () -> Void) throws(HotKeyProblem)
    /// Unregisters the shortcut, if one is registered.
    func unregister()
}

/// A global shortcut through Carbon's `RegisterEventHotKey`, which needs no
/// permission: no Accessibility and no Input Monitoring, because it reads no
/// other key.
///
/// It registers exclusively, so a second app that asks for the same shortcut
/// exclusively is refused, and so is this one when another app holds it so.
/// An app that registered without asking for that cannot be seen, and both
/// then hold it. A shortcut macOS uses itself, such as ⌘ Space for Spotlight,
/// is refused before it is registered. Each register, unregister and refusal
/// is logged in one line, which names the shortcut.
///
/// Each instance registers one shortcut under its own id, and its handler
/// takes only the presses of that id, so the app's shortcuts never reach each
/// other's callback.
@MainActor
final class CarbonHotKey: HotKeyRegistering {
    /// The app's mark on its hot keys' ids, "DBYB".
    private nonisolated static let signature: OSType = 0x4442_5942

    private let id: UInt32
    /// What the shortcut is for, in the log, such as "command bar".
    private let name: String
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var onPress: (@MainActor () -> Void)?
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "shortcut")

    /// A hot key registered under `id`, which no other hot key of the app may
    /// use, and named `name` in the log.
    init(id: UInt32, name: String) {
        self.id = id
        self.name = name
    }

    // The app keeps each instance until it quits, so there is no deinit
    // that removes the handler, which points at this instance unretained.

    func register(_ shortcut: GlobalShortcut, onPress: @escaping @MainActor () -> Void) throws(HotKeyProblem) {
        unregister()
        let subject = "the \(name)'s shortcut \(shortcut.displayName)"
        if Self.isUsedByMacOS(shortcut) {
            log.info("Did not register \(subject, privacy: .public): macOS uses it")
            throw .notAllowed
        }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), Self.carbonModifiers(shortcut.modifiers),
            EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &reference,
        )
        guard status == noErr, let reference else {
            log.info("Did not register \(subject, privacy: .public): status \(status)")
            throw status == eventHotKeyExistsErr ? .inUse : .notAllowed
        }
        hotKey = reference
        self.onPress = onPress
        // A shortcut that registered but would never be heard is refused, so Settings shows it.
        let handlerStatus = installHandler()
        guard handlerStatus == noErr else {
            unregister()
            log.error("Dropped \(subject, privacy: .public): no press handler, status \(handlerStatus)")
            throw .notAllowed
        }
        log.info("Registered \(subject, privacy: .public)")
    }

    func unregister() {
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
        guard let hotKey else { return }
        UnregisterEventHotKey(hotKey)
        self.hotKey = nil
        onPress = nil
        log.info("Unregistered the \(self.name, privacy: .public)'s shortcut")
    }

    /// Installs the handler for presses and returns Carbon's status. Every
    /// handler on the application target sees every hot key of the app, so
    /// it passes on the presses of another id.
    private func installHandler() -> OSStatus {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            var pressed = EventHotKeyID()
            guard let event, let userData,
                  GetEventParameter(
                      event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                      MemoryLayout<EventHotKeyID>.size, nil, &pressed,
                  ) == noErr,
                  pressed.signature == CarbonHotKey.signature
            else { return OSStatus(eventNotHandledErr) }
            let pressedID = pressed.id
            let hotKey = Unmanaged<CarbonHotKey>.fromOpaque(userData).takeUnretainedValue()
            // Carbon calls the application target's handlers on the main thread.
            let isOwn = MainActor.assumeIsolated {
                guard pressedID == hotKey.id else { return false }
                hotKey.onPress?()
                return true
            }
            return isOwn ? noErr : OSStatus(eventNotHandledErr)
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Carbon's modifier mask for `modifiers`.
    private static func carbonModifiers(_ modifiers: GlobalShortcut.Modifiers) -> UInt32 {
        let masks: [(GlobalShortcut.Modifiers, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        return UInt32(masks.filter { modifiers.contains($0.0) }.reduce(0) { $0 | $1.1 })
    }

    /// Whether `shortcut` is one of macOS's own enabled shortcuts, such as
    /// Spotlight's or the input source's, which only reads the list.
    private static func isUsedByMacOS(_ shortcut: GlobalShortcut) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        let modifiers = Int(carbonModifiers(shortcut.modifiers))
        let mask = controlKey | optionKey | shiftKey | cmdKey
        return entries.contains { entry in
            entry[kHISymbolicHotKeyEnabled as String] as? Bool == true
                && entry[kHISymbolicHotKeyCode as String] as? Int == shortcut.keyCode
                && (entry[kHISymbolicHotKeyModifiers as String] as? Int).map { $0 & mask } == modifiers
        }
    }
}
