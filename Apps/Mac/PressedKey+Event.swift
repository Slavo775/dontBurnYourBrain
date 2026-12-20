import AppKit
import DontBurnCore

extension PressedKey {
    /// The key a key-down `event` presses. Only a key event has characters.
    init(_ event: NSEvent) {
        self.init(
            keyCode: Int(event.keyCode), characters: event.characters ?? "",
            charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
            modifiers: GlobalShortcut.modifiers(of: event.modifierFlags), isRepeat: event.isARepeat,
        )
    }
}
