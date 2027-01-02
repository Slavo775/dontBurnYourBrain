import Foundation

/// One place in a tracker that a project's issues can come from, such as a
/// Jira project or a Trello board.
public struct TrackerScope: Hashable, Sendable {
    /// What ``SchemaV16/Project/trackerScope`` stores, such as the Jira project key `ACM`.
    public let id: String
    /// The name the tracker shows.
    public let name: String
    /// Whether nobody but the owner sees what is in it, or `nil` for a tracker that does not say.
    public let isPrivate: Bool?
    /// The host of the site the tracker sends the time in it on to, in small
    /// letters, such as `acme.atlassian.net`, or `nil` for nowhere.
    public let sendsTimeTo: String?

    /// The scope `id`, named `name`, private or not where that is known,
    /// whose time the tracker `sendsTimeTo` another site, or nowhere.
    public init(id: String, name: String, isPrivate: Bool? = nil, sendsTimeTo: String? = nil) {
        self.id = id
        self.name = name
        self.isPrivate = isPrivate
        self.sendsTimeTo = sendsTimeTo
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

public extension [TrackerScope] {
    /// The one a project named `name` would take, as its name says, or `nil` for none.
    func named(as name: String) -> TrackerScope? {
        first { $0.isNamed(as: name) }
    }

    /// The name of the scope `id` among these, or `id` while it is not here or has no name.
    func shownName(of id: String) -> String {
        first { $0.id == id && !$0.name.isBlank }?.name ?? id
    }
}

extension String {
    /// Whether it is the title `other`, whatever its case and its accents.
    func isSameTitle(as other: String) -> Bool {
        compare(other, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
