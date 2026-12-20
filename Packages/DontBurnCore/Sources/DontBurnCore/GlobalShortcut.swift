/// A key pressed together with modifier keys, which the app registers with
/// the system so it works from any app.
///
/// The key is the Mac's virtual key code, the same on every keyboard layout.
public struct GlobalShortcut: Equatable, Sendable {
    /// The modifier keys held with the key.
    public struct Modifiers: OptionSet, Sendable {
        /// The bits ⌃ 1, ⌥ 2, ⇧ 4 and ⌘ 8, which `commandBar.modifiers` and
        /// `sessionSwitcher.modifiers` store, so they must never change.
        public let rawValue: Int

        /// The modifiers of `rawValue`, in the bits the defaults store, so they must never change.
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// ⌃
        public static let control = Self(rawValue: 1 << 0)
        /// ⌥
        public static let option = Self(rawValue: 1 << 1)
        /// ⇧
        public static let shift = Self(rawValue: 1 << 2)
        /// ⌘
        public static let command = Self(rawValue: 1 << 3)
        /// All four.
        public static let all: Self = [.control, .option, .shift, .command]
    }

    /// The command bar's shortcut when none is chosen: ⌥ Space.
    public static let commandBar = Self(validKeyCode: 49, modifiers: .option)

    /// The session switcher's shortcut when none is chosen: ⌥ Tab.
    public static let sessionSwitcher = Self(validKeyCode: 48, modifiers: .option)

    /// The virtual key codes of the modifier keys themselves, from right ⌘ to
    /// fn, which never make a shortcut on their own.
    private static let modifierKeyCodes = 54 ... 63

    /// The virtual key codes of Space and of F1 to F20, the only keys ⌘
    /// alone may take.
    private static let keysForCommandAlone: Set = [
        49, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// The virtual key code, from 0 to 127.
    public let keyCode: Int
    /// The modifier keys, at least one of ⌘, ⌃ and ⌥.
    public let modifiers: Modifiers

    /// The shortcut, or `nil` when it cannot be one: the key is no key or a
    /// modifier key, a modifier is unknown, none of ⌘, ⌃ and ⌥ is held, or
    /// it is an app's command (see `isAppCommand`). Shift alone is not
    /// enough, since it only types capitals.
    public init?(keyCode: Int, modifiers: Modifiers) {
        guard (0 ... 127).contains(keyCode), !Self.modifierKeyCodes.contains(keyCode),
              Modifiers.all.isSuperset(of: modifiers), !modifiers.subtracting(.shift).isEmpty,
              !Self.isAppCommand(keyCode: keyCode, modifiers: modifiers)
        else { return nil }
        self.init(validKeyCode: keyCode, modifiers: modifiers)
    }

    private init(validKeyCode: Int, modifiers: Modifiers) {
        keyCode = validKeyCode
        self.modifiers = modifiers
    }

    /// Whether ⌘ alone, or ⌘⇧ alone, is held with a key other than Space and
    /// the F-keys. Apps use these for their own commands, such as ⌘W and ⌘Q,
    /// so a global shortcut on one would take it from every app.
    public static func isAppCommand(keyCode: Int, modifiers: Modifiers) -> Bool {
        modifiers.subtracting(.shift) == .command && !keysForCommandAlone.contains(keyCode)
    }

    /// The shortcut read back from outside, such as the defaults:
    /// `keyCode` and `modifiers` when they make one that is not `other`, the
    /// app's other global shortcut, otherwise `fallback`.
    public static func remembered(keyCode: Int?, modifiers: Int?, fallback: Self, besides other: Self? = nil) -> Self {
        guard let keyCode, let modifiers,
              let kept = Self(keyCode: keyCode, modifiers: Modifiers(rawValue: modifiers)), kept != other
        else { return fallback }
        return kept
    }

    /// Whether none of the shortcut's own modifiers is among `held`, so the
    /// shortcut was let go. ⇧ held alone lets go of ⌥ Tab, but not of ⌃⇧F12.
    public func isReleased(holding held: Modifiers) -> Bool {
        modifiers.isDisjoint(with: held)
    }

    /// What the shortcut recorder does with a key pressed while it waits.
    public enum Recording: Equatable, Sendable {
        /// Stops, and the old shortcut stays: Escape alone.
        case cancel
        /// Takes `shortcut` as the new one, and stops.
        case record(GlobalShortcut)
        /// Keeps waiting, saying that the key needs ⌘, ⌃ or ⌥. Any other key
        /// that cannot be a shortcut says so too.
        case refuseNoModifier
        /// Keeps waiting, saying that apps use ⌘ with this key, see ``isAppCommand(keyCode:modifiers:)``.
        case refuseAppCommand
        /// Keeps waiting, saying that the app's other global shortcut uses the keys.
        case refuseOther
    }

    /// What the recorder does with the key `keyCode` pressed with
    /// `modifiers`, with `other` the app's other global shortcut, if any.
    public static func recording(keyCode: Int, modifiers: Modifiers, besides other: Self?) -> Recording {
        if keyCode == 53, modifiers.isEmpty {
            return .cancel
        }
        guard let new = Self(keyCode: keyCode, modifiers: modifiers) else {
            return isAppCommand(keyCode: keyCode, modifiers: modifiers) ? .refuseAppCommand : .refuseNoModifier
        }
        return new == other ? .refuseOther : .record(new)
    }
}
