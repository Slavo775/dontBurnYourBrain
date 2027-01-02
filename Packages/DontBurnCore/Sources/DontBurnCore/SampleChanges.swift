#if DEBUG
import Foundation
import Synchronization

/// What was created, finished and noted in a ``SampleIssueTracker``, in memory.
final class SampleChanges: Sendable {
    private struct State {
        var created: [(draft: UUID, issue: Issue)] = []
        var done: Set<String> = []
        var notes: [String: IssueNote] = [:]
        var scopes: [TrackerScope] = []
    }

    private let state = Mutex(State())

    /// The issues created, one for each draft.
    var created: [Issue] {
        state.withLock { $0.created.map(\.issue) }
    }

    /// The scopes made.
    var scopes: [TrackerScope] {
        state.withLock { $0.scopes }
    }

    func add(_ scope: TrackerScope) {
        state.withLock { $0.scopes.append(scope) }
    }

    /// The issue made for the draft `id`, or `nil`.
    func issue(for id: UUID) -> Issue? {
        state.withLock { state in state.created.first { $0.draft == id }?.issue }
    }

    /// The issue of `draft`, made now with the number after those of
    /// `others` and the ones made before, or the one made for it already.
    func create(_ draft: IssueDraft, after others: [Issue]) -> Issue {
        state.withLock { state in
            if let same = state.created.first(where: { $0.draft == draft.id }) {
                return same.issue
            }
            let issues = others + state.created.map(\.issue)
            let last = issues.compactMap { $0.key.split(separator: "-").last.flatMap { Int($0) } }.max() ?? 0
            let letters = issues.first?.key.split(separator: "-").first.map(String.init) ?? "T"
            let issue = Issue(
                trackerKind: issues.first?.trackerKind, key: "\(letters)-\(last + 1)", title: draft.title,
            )
            state.created.append((draft.id, issue))
            return issue
        }
    }

    func isDone(_ key: String) -> Bool {
        state.withLock { $0.done.contains(key) }
    }

    func set(_ key: String, isDone: Bool) {
        state.withLock { state in
            if isDone {
                state.done.insert(key)
            } else {
                state.done.remove(key)
            }
        }
    }

    func keep(_ note: IssueNote, on key: String) {
        state.withLock { $0.notes[key] = note }
    }

    func lastNote(on key: String) -> IssueNote? {
        state.withLock { $0.notes[key] }
    }
}
#endif
