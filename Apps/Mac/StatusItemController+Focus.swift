import AppKit
import DontBurnCore

extension StatusItemController {
    /// ⌘1 to ⌘9, with ⌘ alone, in the wide panel: focuses the session listed
    /// at that place under the chosen chip. A row without Focus does nothing,
    /// and the column ignores it while another Focus runs. Returns whether
    /// the key was one of them.
    func focusSession(_ event: NSEvent) -> Bool {
        guard !event.modifierFlags.contains(.shift), let number = event.charactersIgnoringModifiers.flatMap(Int.init),
              (1 ... SessionList.keyedRowCount).contains(number)
        else { return false }
        if !event.isARepeat, let row = sessions.list.focusableRow(onKey: number) {
            sessions.focus(row.id)
        }
        return true
    }
}
