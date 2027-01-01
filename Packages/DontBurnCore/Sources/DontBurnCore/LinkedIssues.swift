import Foundation
import SwiftData

/// The issues a project's entries named, the latest first, each as an entry
/// linked it, and only those the project can still link, see
/// ``Issue/linkable(for:)``.
///
/// They come from the store only as far back as they are needed, so a picker
/// opens as fast with a year of history as with a week. A project whose time
/// is not tracked links nothing, so nothing is read for it.
struct LinkedIssues {
    /// How many of the newest entries with an issue a list reads: a few, and
    /// only when those name too few issues, as far back as it ever looks,
    /// which is about three months of a busy project.
    static let reads = [64, 512]
    /// How many entries are read to find one issue's title.
    static let titleRead = 16

    /// How many entries were read so far, which a test bounds.
    private(set) var entriesRead = 0

    private let project: Project

    /// The issues of `project`'s entries.
    init(of project: Project) {
        self.project = project
    }

    /// The latest issues, each key once, at most `limit`, each named as the
    /// latest entry with a title names it. Without `includingOwnTasks`, only
    /// the project's tracker's.
    mutating func recent(limit: Int, includingOwnTasks: Bool) -> [Issue] {
        guard Issue.isOffered(for: project) else { return [] }
        var issues: [Issue] = [], found: [Issue] = []
        for count in Self.reads {
            let entries = entries(naming: nil, atMost: count)
            issues = linkable(entries).filter { includingOwnTasks || $0.trackerKind != .ownTasks }
            var keys: Set<String> = []
            found = issues.filter { keys.insert($0.key).inserted }
            if found.count >= limit || entries.count < count {
                break
            }
        }
        return found.prefix(limit).map { issue in
            guard issue.title.isEmpty else { return issue }
            return issues.first { $0.key == issue.key && !$0.title.isEmpty } ?? titled(key: issue.key) ?? issue
        }
    }

    /// `key` as the latest entry with a title names it, or `nil` when none does.
    mutating func titled(key: String) -> Issue? {
        guard Issue.isOffered(for: project) else { return nil }
        return linkable(entries(naming: key, atMost: Self.titleRead)).first { $0.key == key && !$0.title.isEmpty }
    }

    private func linkable(_ entries: [TimeEntry]) -> [Issue] {
        entries.compactMap(\.issueLink?.issue).filter { $0.linkable(for: project) != nil }
    }

    /// The project's newest entries with an issue, or with a title for `key`
    /// when given, the latest first, at most `count`.
    private mutating func entries(naming key: String?, atMost count: Int) -> [TimeEntry] {
        var newest = FetchDescriptor(predicate: fits(key), sortBy: [SortDescriptor(\.start, order: .reverse)])
        newest.fetchLimit = count
        newest.relationshipKeyPathsForPrefetching = [\.issueLink]
        // A project in no store, as a preview's may be, and a read that failed fall back to the entries it holds.
        let read = (try? project.modelContext?.fetch(newest)) ?? held(naming: key, atMost: count)
        entriesRead += read.count
        return read
    }

    /// Which entries ``entries(naming:atMost:)`` reads.
    private func fits(_ key: String?) -> Predicate<TimeEntry> {
        let id = project.id
        guard let key else {
            return #Predicate { $0.project?.id == id && $0.issueLink != nil }
        }
        return #Predicate { $0.project?.id == id && $0.issueLink?.key == key && $0.issueLink?.title != "" }
    }

    /// ``entries(naming:atMost:)`` out of the entries the project holds in memory.
    private func held(naming key: String?, atMost count: Int) -> [TimeEntry] {
        let entries = (project.entries ?? []).filter { entry in
            guard let link = entry.issueLink else { return false }
            return key.map { $0 == link.key && !link.title.isEmpty } ?? true
        }
        return Array(entries.sorted { $0.start > $1.start }.prefix(count))
    }
}
