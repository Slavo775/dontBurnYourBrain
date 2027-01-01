public extension String {
    /// Whether this name counts as none: it is empty or holds only whitespace,
    /// such as spaces, tabs and line breaks.
    ///
    /// The name of a workspace, a project or a preset is stored as typed.
    /// Only where it is shown does a blank one read as a name that is missing.
    var isBlank: Bool {
        allSatisfy(\.isWhitespace)
    }
}
