import Foundation
import SwiftData

/// What a stretch of time was for, as a tracker that keeps time on any work
/// is told, see ``TrackerCapability/keepAnyTime``: an issue of another
/// tracker, an own task, meetings, or nothing in particular.
public struct TimeTopic: Equatable, Sendable {
    /// What tells it apart in its project: an issue's key, an own task's
    /// identifier, ``meetingsKey``, or empty for the rest. A Trello card's
    /// address, since its number names it only on its board.
    public let key: String
    /// The issue's or the task's title, or empty for none.
    public let title: String
    /// What another tracker knows it by wherever it is written: its `https`
    /// address, or else its key. `nil` when it has neither, as a card known
    /// by its number alone.
    public let link: String?

    /// The key of meetings that name no issue.
    static let meetingsKey = "meetings"
    /// The time that is for no issue and no meeting.
    static let rest = TimeTopic(key: "", title: "", link: nil)
    /// The meetings that name no issue.
    static let meetings = TimeTopic(key: meetingsKey, title: "", link: nil)

    /// Whether it is meetings that name no issue.
    public var isMeetings: Bool {
        key == Self.meetingsKey
    }

    /// `issue` of another tracker, or one typed by hand.
    init(_ issue: Issue) {
        let address = issue.webAddress.map(\.absoluteString)
        key = issue.trackerKind == .trello ? address ?? issue.key : issue.key
        title = issue.title.isEmpty ? issue.key : issue.title
        link = [address, issue.key].compactMap(\.self).first(where: TasksApp.isLink)
    }

    private init(key: String, title: String, link: String?) {
        self.key = key
        self.title = title
        self.link = link
    }
}

/// A worklog on work of any tracker, and the issue that holds it.
public struct CopiedWorklog: Equatable, Sendable {
    /// The issue's key.
    public let issueKey: String
    /// The worklog.
    public let worklog: Worklog
}

extension TimeTopic {
    /// What `entry` was for, or `nil` for one on an issue of the account
    /// `accountID`, whose time that tracker gets as its own.
    init?(of entry: TimeEntry, besides accountID: UUID) {
        guard let link = entry.issueLink else {
            self = entry.kind == .meeting ? .meetings : .rest
            return
        }
        guard link.trackerAccount?.id != accountID else { return nil }
        self = link.trackerKind == .ownTasks ? Self(task: link, in: entry.project) : Self(link.issue)
    }

    /// The own task that `link` names, by its title now, or the one the link
    /// saved once the task is gone. Its reference is its ticket when it is one.
    private init(task link: IssueLink, in project: Project?) {
        let task = project?.ownTasks?.first { $0.id.uuidString == link.key }
        self.init(
            key: link.key, title: task?.title ?? link.title,
            link: task?.reference.flatMap { TasksApp.isLink($0) ? $0 : nil },
        )
    }

    /// What the time of `copy`, an add whose answer was lost, was for when it went out.
    init(of copy: TimeCopy) {
        self.init(key: copy.topicKey, title: copy.sentTitle, link: copy.sentLink)
    }

    /// What `key` names in `project`: the issue as its latest link with that
    /// key and a title knows it, or by the key alone.
    init(key: String, in project: Project, _ context: ModelContext) throws {
        guard !key.isEmpty else {
            self = .rest
            return
        }
        guard key != Self.meetingsKey else {
            self = .meetings
            return
        }
        if let task = project.ownTasks?.first(where: { $0.id.uuidString == key }) {
            self.init(key: key, title: task.title, link: task.reference.flatMap { TasksApp.isLink($0) ? $0 : nil })
            return
        }
        // A card is known by its address, and by its number where time was accepted for it.
        let address: String? = key
        let links = try context.fetch(FetchDescriptor<IssueLink>(
            predicate: #Predicate { $0.key == key || $0.webAddress == address },
        ))
        .filter { $0.entry?.project?.id == project.id }
        .sorted { ($0.entry?.start ?? .distantPast) < ($1.entry?.start ?? .distantPast) }
        let known = links.last { !$0.title.isEmpty } ?? links.last
        self.init(known?.issue ?? Issue(
            trackerKind: nil, key: key, title: "", webAddress: IssueReport.address(from: key),
        ))
    }
}
