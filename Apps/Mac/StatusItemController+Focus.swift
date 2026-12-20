import DontBurnCore

extension StatusItemController {
    /// ⌘`key` in the wide panel: focuses the session listed at that place
    /// under the chosen chip. A row without Focus does nothing, and the
    /// column ignores it while another Focus runs.
    func focusSession(onKey key: Int) {
        if let row = sessions.list.focusableRow(onKey: key) {
            sessions.focus(row.id)
        }
    }
}
