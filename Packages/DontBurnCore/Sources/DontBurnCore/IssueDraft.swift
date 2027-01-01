import Foundation

/// An issue to create in a tracker, see ``TrackerCapability/createIssue``.
public struct IssueDraft: Sendable {
    /// The draft's own identifier. The tracker keeps it, so asking twice for
    /// the same draft, as after an answer that was lost, makes one issue.
    public let id: UUID
    /// The title.
    public let title: String
    /// What it refers to, such as a ticket's key or an `https` address, or empty.
    public let reference: String

    /// A draft of an issue named `title` that refers to `reference`.
    public init(id: UUID, title: String, reference: String) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
