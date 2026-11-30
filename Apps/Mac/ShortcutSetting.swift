import DontBurnCore
import Foundation

/// One of the app's global shortcuts, the command bar's or the session
/// switcher's: whether it is on, its keys, and what the system said when it
/// was registered.
///
/// Kept in the app's own defaults, as `<name>.shortcutOn`, `<name>.keyCode`
/// and `<name>.modifiers`, such as `commandBar.keyCode` and
/// `sessionSwitcher.keyCode`, or in memory only without them, as for the
/// sample data. On by default in the Release build and off in Dev, so two
/// builds never fight over one shortcut. A change registers again at once.
///
/// The two shortcuts never have the same keys. Kept keys that are the other's
/// fall back to the default. When the default is the other's too, which keys
/// kept from before card 54 can do, the switcher gives way to the command bar.
@MainActor
@Observable
final class ShortcutSetting {
    /// Which of the app's global shortcuts it is.
    enum Kind: Equatable {
        case commandBar
        case sessionSwitcher

        /// The keys when none were chosen.
        var fallback: GlobalShortcut {
            switch self {
            case .commandBar: .commandBar
            case .sessionSwitcher: .sessionSwitcher
            }
        }

        /// The first part of its keys in the defaults.
        fileprivate var defaultsName: String {
            switch self {
            case .commandBar: "commandBar"
            case .sessionSwitcher: "sessionSwitcher"
            }
        }

        /// Its hot key's id, which no other hot key of the app has.
        fileprivate var hotKeyID: UInt32 {
            switch self {
            case .commandBar: 1
            case .sessionSwitcher: 2
            }
        }

        /// What it is for, in the log.
        fileprivate var logName: String {
            switch self {
            case .commandBar: "command bar"
            case .sessionSwitcher: "session switcher"
            }
        }
    }

    let kind: Kind

    /// Whether the shortcut is registered. Off, nothing is.
    var isOn: Bool {
        didSet {
            defaults?.set(isOn, forKey: isOnKey)
            changed()
        }
    }

    /// The keys.
    var shortcut: GlobalShortcut {
        didSet {
            defaults?.set(shortcut.keyCode, forKey: keyCodeKey)
            defaults?.set(shortcut.modifiers.rawValue, forKey: modifiersKey)
            changed()
        }
    }

    /// Whether Settings is waiting for new keys. Meanwhile neither shortcut
    /// is registered, so the keys reach Settings even when they are the
    /// current ones or the other shortcut's.
    var isRecording = false {
        // Only on a change, so closing Settings leaves no gap in which another app could take the shortcut.
        didSet {
            if isRecording != oldValue {
                changed()
            }
        }
    }

    /// What the system refused at the last registration, or `nil`.
    private(set) var problem: HotKeyProblem?

    /// The shortcut registered now, or `nil`.
    private(set) var registered: GlobalShortcut?

    /// Called on each press of the registered shortcut.
    @ObservationIgnored var onPress: @MainActor () -> Void = {}

    /// The app's other global shortcut, whose keys this one never takes, or
    /// `nil` when there is none, as without a store.
    @ObservationIgnored weak var other: ShortcutSetting?

    @ObservationIgnored private let hotKey: any HotKeyRegistering
    @ObservationIgnored private let defaults: UserDefaults?

    /// The `kind` of shortcut kept in `defaults`, or in memory when it is
    /// `nil`, on by default when `isOnByDefault`. Kept keys that make none,
    /// or that are `other`'s, fall back to the kind's default. Nothing is
    /// registered until ``apply()``. The hot key is Carbon's unless one is given.
    init(
        kind: Kind, defaults: UserDefaults?, isOnByDefault: Bool, other: ShortcutSetting? = nil,
        hotKey: (any HotKeyRegistering)? = nil,
    ) {
        self.kind = kind
        self.defaults = defaults
        self.other = other
        self.hotKey = hotKey ?? CarbonHotKey(id: kind.hotKeyID, name: kind.logName)
        isOn = defaults?.object(forKey: "\(kind.defaultsName).shortcutOn") as? Bool ?? isOnByDefault
        shortcut = GlobalShortcut.remembered(
            keyCode: defaults?.object(forKey: "\(kind.defaultsName).keyCode") as? Int,
            modifiers: defaults?.object(forKey: "\(kind.defaultsName).modifiers") as? Int,
            fallback: kind.fallback,
            besides: other?.shortcut,
        )
    }

    private var isOnKey: String {
        "\(kind.defaultsName).shortcutOn"
    }

    private var keyCodeKey: String {
        "\(kind.defaultsName).keyCode"
    }

    private var modifiersKey: String {
        "\(kind.defaultsName).modifiers"
    }

    /// Registers the shortcut while it is on and neither recorder waits, and
    /// unregisters it otherwise. The switcher gives way to the command bar
    /// when both are on with the same keys.
    func apply() {
        unregister()
        guard isOn, !isRecording, other?.isRecording != true else { return }
        if kind == .sessionSwitcher, let other, other.isOn, other.shortcut == shortcut {
            problem = .usedBy(other.kind)
            return
        }
        do {
            try hotKey.register(shortcut) { [weak self] in self?.onPress() }
            registered = shortcut
        } catch {
            problem = error
        }
    }

    private func unregister() {
        hotKey.unregister()
        registered = nil
        problem = nil
    }

    /// Registers both shortcuts again, since either may wait for the other.
    /// Both are let go first and the command bar's comes back first, so the
    /// keys the switcher gave way on are free for it.
    private func changed() {
        let both = (kind == .commandBar ? [self, other] : [other, self]).compactMap(\.self)
        for setting in both {
            setting.unregister()
        }
        for setting in both {
            setting.apply()
        }
    }
}
