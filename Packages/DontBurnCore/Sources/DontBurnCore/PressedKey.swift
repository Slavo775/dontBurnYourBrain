/// A key pressed in one of the app's panels, read without AppKit, so what
/// each key does there can be decided, and tested, apart from the panel.
public struct PressedKey: Equatable, Sendable {
    /// The Mac's virtual key code, the same on every keyboard layout.
    public let keyCode: Int
    /// What the key types with the modifiers held, empty when it types nothing.
    public let characters: String
    /// What the key types as if no modifier but ⇧ were held, empty when it types nothing.
    public let charactersIgnoringModifiers: String
    /// The modifier keys held with it.
    public let modifiers: GlobalShortcut.Modifiers
    /// Whether it is a repeat, sent while the key is held down.
    public let isRepeat: Bool

    /// The key `keyCode`, typing `characters`, or
    /// `charactersIgnoringModifiers` without the modifiers when they differ,
    /// with `modifiers` held, on its first press or, when `isRepeat`, held down.
    public init(
        keyCode: Int, characters: String = "", charactersIgnoringModifiers: String? = nil,
        modifiers: GlobalShortcut.Modifiers = [], isRepeat: Bool = false,
    ) {
        self.keyCode = keyCode
        self.characters = characters
        self.charactersIgnoringModifiers = charactersIgnoringModifiers ?? characters
        self.modifiers = modifiers
        self.isRepeat = isRepeat
    }

    /// Whether it is Return or the keypad's Enter.
    public var isReturn: Bool {
        keyCode == 36 || keyCode == 76
    }

    /// Whether it is Escape.
    public var isEscape: Bool {
        keyCode == 53
    }

    /// Which way it moves the selection of a list: `-1` for ↑, `1` for ↓, and `nil` for every other key.
    public var listStep: Int? {
        switch keyCode {
        case 126: -1
        case 125: 1
        default: nil
        }
    }
}
