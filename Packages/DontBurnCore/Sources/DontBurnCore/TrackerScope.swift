import Foundation

/// One place in a tracker that a project's issues can come from, such as a
/// Jira project or a Trello board.
public struct TrackerScope: Hashable, Sendable {
    /// What ``SchemaV3/Project/trackerScope`` stores, such as the Jira project key `ACM`.
    public let id: String
    /// The name the tracker shows.
    public let name: String

    /// The scope `id`, named `name`.
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

extension TrackerScope {
    /// Whether it goes by `name`, or its id does. The letters and digits
    /// alone count, as in a tracker that would give this one for that name:
    /// "E-shop" is "eshop".
    func isNamed(as name: String) -> Bool {
        let bare = { (name: String) in
            name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber }
        }
        let name = bare(name)
        return !name.isEmpty && [self.name, id].contains { bare($0) == name }
    }
}

extension String {
    /// Whether it is the title `other`, whatever its case and its accents.
    func isSameTitle(as other: String) -> Bool {
        compare(other, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
