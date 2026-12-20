/// The session switcher's strip: one tile per session, and the one that
/// letting go of the shortcut jumps to.
///
/// It shows every session, whatever chip the panel has chosen, in the order
/// of ``SessionList/rows``, so the sessions that wait come first. Stepping
/// passes over a session without Focus, and wraps around at either end.
public struct SessionSwitcher: Equatable, Sendable {
    /// Which way a press of the shortcut steps.
    public enum Direction: Equatable, Sendable {
        /// To the next session that has Focus.
        case forward
        /// To the one before, with ⇧ added to the shortcut.
        case backward
    }

    /// The tiles, one per session.
    public let rows: [SessionList.Row]
    /// The place in ``rows`` of the selected session, or `nil` when no session has Focus.
    public private(set) var selection: Int?

    /// The strip for `list`, which should be the list under
    /// ``SessionFilter/all``. The first session with Focus is selected.
    public init(list: SessionList) {
        rows = list.rows
        selection = rows.firstIndex(where: \.canFocus)
    }

    /// The selected session, which letting go jumps to, or `nil` for none.
    public var selected: SessionList.Row? {
        selection.map { rows[$0] }
    }

    /// Selects the next session with Focus in `direction`, wrapping around.
    /// With none, nothing is selected.
    public mutating func step(_ direction: Direction) {
        let focusable = rows.indices.filter { rows[$0].canFocus }
        guard let current = selection.flatMap(focusable.firstIndex(of:)) else {
            selection = focusable.first
            return
        }
        let offset = direction == .forward ? 1 : focusable.count - 1
        selection = focusable[(current + offset) % focusable.count]
    }

    /// Which way the key `keyCode` with `modifiers` steps while the strip of
    /// `shortcut` is open: forward for the shortcut itself, backward for it
    /// with ⇧ added, and `nil` for any other key. A shortcut that holds ⇧
    /// already has no way back.
    public static func direction(
        ofKey keyCode: Int, modifiers: GlobalShortcut.Modifiers, for shortcut: GlobalShortcut,
    ) -> Direction? {
        guard keyCode == shortcut.keyCode else { return nil }
        if modifiers == shortcut.modifiers {
            return .forward
        }
        if !shortcut.modifiers.contains(.shift), modifiers == shortcut.modifiers.union(.shift) {
            return .backward
        }
        return nil
    }

    /// What a key asks of the open strip.
    public enum KeyIntent: Equatable, Sendable {
        /// Closes the strip with no jump.
        case close
        /// Steps in `direction`.
        case step(Direction)
        /// Nothing, and the key goes no further.
        case nothing
    }

    /// What `key` asks of the strip of `shortcut` while it is open. Escape,
    /// with any modifier, closes it. The shortcut's keys step forward, and
    /// with ⇧ added they step back, as ``direction(ofKey:modifiers:for:)``
    /// says, a held key again on each repeat, as macOS's own app switcher
    /// does. Every other key does nothing, as every key is the strip's while
    /// it is open, so none reaches the app's menu, such as ⌘Q.
    public static func intent(of key: PressedKey, for shortcut: GlobalShortcut) -> KeyIntent {
        if key.isEscape {
            return .close
        }
        return direction(ofKey: key.keyCode, modifiers: key.modifiers, for: shortcut).map(KeyIntent.step) ?? .nothing
    }
}
