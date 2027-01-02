import Foundation

// The owner's tools belong together, and each is one click away from the
// others. Every one of them has an address that brings it to the front, this
// app too. An address shows something, and never changes anything.

/// One of the owner's other tools on this Mac, which this app brings to the front.
public enum OtherTool: CaseIterable, Identifiable, Sendable {
    /// The Tasks app, which keeps his tasks. See ``TasksApp``.
    case tasks
    /// insight-flow, which keeps his agents and the steps they work in. It is
    /// a server on this Mac and no app, so the Tasks app starts it and shows
    /// its pages in a window.
    case insightFlow
    /// AI Session Lab, which shows what his agents' sessions did.
    case sessionLab

    /// The first version of the tools' apps that knows the addresses here.
    static let leastVersion = "0.6.0"
    /// The longest name of a folder that the tools take, in characters.
    static let folderLimit = 400

    public var id: Self {
        self
    }

    /// The tool's name, the same in every language.
    public var name: String {
        switch self {
        case .tasks: "Tasks"
        case .insightFlow: "insight-flow"
        case .sessionLab: "AI Session Lab"
        }
    }

    /// The bundle identifier of the app that answers the tool's addresses.
    public var bundleIdentifier: String {
        switch self {
        case .tasks, .insightFlow: TasksApp.bundleIdentifier
        case .sessionLab: "io.github.slavo775.ai-session-lab"
        }
    }

    /// The scheme of the tool's addresses.
    private var scheme: String {
        switch self {
        case .tasks, .insightFlow: TasksApp.scheme
        case .sessionLab: "ai-session-lab"
        }
    }

    /// The address that brings the tool to the front, and starts it when it does not run.
    public var address: URL? {
        URL(string: self == .insightFlow ? "\(scheme)://insight-flow" : "\(scheme)://open")
    }

    /// The address that shows an agent session, or `nil` when there is
    /// nothing to show: the session `id` itself in AI Session Lab, and the
    /// project in its `folder` in the other two.
    ///
    /// The tools know a project by its folder, written as Claude Code names
    /// its own folders: a hyphen for each character but `A` to `Z`, `a` to
    /// `z` and the digits. So an address holds nothing that needs escaping.
    public func address(ofSession id: String, in folder: String) -> URL? {
        if self == .sessionLab {
            return id.wholeMatch(of: /[0-9A-Za-z_-]{8,64}/) == nil ? nil : URL(string: "\(scheme)://\(id)")
        }
        let units = folder.utf16
        guard folder.hasPrefix("/"), (2 ... Self.folderLimit).contains(units.count) else { return nil }
        let name = String(units.map { unit -> Character in
            guard let scalar = Unicode.Scalar(unit), scalar.isASCII else { return "-" }
            let character = Character(scalar)
            return character.isLetter || character.isNumber ? character : "-"
        })
        return URL(string: self == .insightFlow ? "\(scheme)://insight-flow/\(name)" : "\(scheme)://project/\(name)")
    }

    /// Whether the app whose `Info.plist` says `info` answers the tool's
    /// addresses: it is the tool's own app, in a version that knows them, or
    /// `later` for an address that came after those.
    public func isAnswered(by info: [String: Any], since later: String? = nil) -> Bool {
        guard info["CFBundleIdentifier"] as? String == bundleIdentifier,
              let version = info["CFBundleShortVersionString"] as? String,
              version.compare(later ?? Self.leastVersion, options: .numeric) != .orderedAscending
        else { return false }
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        return types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains(scheme) == true }
    }

    /// The tools whose apps `raw` names by bundle identifier, separated by
    /// commas, which a check asks to read as not on this Mac. See ``InstalledStandIn``.
    public static func notInstalled(from raw: String) -> Set<OtherTool> {
        guard raw.utf8.count <= InstalledStandIn.maximumLength else { return [] }
        let names = Set(raw.split(separator: ",").map(String.init))
        return Set(allCases.filter { names.contains($0.bundleIdentifier) })
    }
}
