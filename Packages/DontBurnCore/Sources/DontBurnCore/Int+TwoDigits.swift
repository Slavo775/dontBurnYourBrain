extension Int {
    /// The number as a clock writes minutes and seconds: `07`, `42`.
    var twoDigits: String {
        self < 10 ? "0\(self)" : "\(self)"
    }
}
