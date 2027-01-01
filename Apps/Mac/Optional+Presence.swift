extension Optional {
    /// Whether there is one. Setting it to `false` lets it go, so a dialog
    /// about a value can be shown with `$value.isPresent`, and closing it clears the value.
    var isPresent: Bool {
        get { self != nil }
        set {
            if !newValue {
                self = nil
            }
        }
    }
}
