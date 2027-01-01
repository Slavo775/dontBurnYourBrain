import Foundation

// What a typed text names: an issue by its key or its address, or nothing.

extension IssuePicker {
    /// The issue `text` names by its key: a key such as `ACM-412`, taken in
    /// capitals, or `#31`, or an `https` address whose path holds such a
    /// key, which goes with it. `nil` for any other text, which the tracker
    /// searches for.
    public nonisolated static func typedIssue(_ text: String) -> Issue? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = key(in: text) {
            return Issue(trackerKind: nil, key: key, title: "")
        }
        guard let address = IssueReport.address(from: text) else { return nil }
        // ponytail: the last part of the path that reads as a key, as Jira's
        // `/browse/ACM-412`. An address that holds its key otherwise, as
        // Trello's card addresses do, offers none, and its tracker finds it.
        let key = address.pathComponents.reversed().lazy.compactMap(Self.key(in:)).first
        return key.map { Issue(trackerKind: nil, key: $0, title: "", webAddress: address) }
    }

    /// Whether `text` names an issue, by its key or by an address, rather
    /// than words to search for.
    static func isReference(_ text: String) -> Bool {
        typedIssue(text) != nil || IssueReport.address(from: text) != nil
    }

    /// `text` as a key: `ACM-412` in capitals, or `#31`, no longer than a
    /// report's key may be. `nil` for anything else. The command bar reads
    /// its keys with it too.
    nonisolated static func key(in text: String) -> String? {
        guard text.utf8.count <= IssueReport.maximumKeyLength else { return nil }
        if text.wholeMatch(of: /#[0-9]+/) != nil {
            return text
        }
        return text.wholeMatch(of: /[A-Za-z][A-Za-z0-9_]*-[0-9]+/) == nil ? nil : text.uppercased()
    }
}
