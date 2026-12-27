/// This app's own address, by which the owner's other tools bring it to the front.
///
/// It is `dontburn://open`, and `dontburn-dev://open` for the Dev build. Any
/// program can open it, so it only shows the main window. Everything else
/// that comes by the same scheme does nothing.
public enum AppAddress {
    /// The scheme of the build with `bundleIdentifier`: the end of the
    /// identifier, after the owner's part, with a hyphen for each dot. So
    /// `io.github.slavo775.dontburn.dev` has `dontburn-dev`. `project.yml`
    /// names the same one, for macOS.
    public static func scheme(ofBundle bundleIdentifier: String) -> String? {
        let parts = bundleIdentifier.split(separator: ".", omittingEmptySubsequences: false).dropFirst(3)
        return parts.isEmpty || parts.contains("") ? nil : parts.joined(separator: "-")
    }

    /// Whether `text`, which another program opened as an address, asks the
    /// build with `bundleIdentifier` to show its main window.
    public static func asksForWindow(_ text: String, bundleIdentifier: String) -> Bool {
        guard let scheme = scheme(ofBundle: bundleIdentifier) else { return false }
        return text == "\(scheme)://open" || text == "\(scheme)://open/"
    }
}
