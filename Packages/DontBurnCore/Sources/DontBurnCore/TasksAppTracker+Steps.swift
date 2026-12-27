import Foundation

// What the owner says of a task from the panel: that it is done and how it
// was solved, or a note, which may say that something went wrong.

public extension TasksAppTracker {
    /// Sets the task `issueKey` to done. `solution` goes under what the task
    /// says of its solution already, so nothing an agent wrote is lost, and
    /// not again when it is there, as after an answer that was lost. What
    /// such a try sent gives way to it when he changed the text since.
    func finishIssue(_ issueKey: String, solution: String, insteadOf lost: [String]) async throws {
        let client = try await connected()
        var solutions: String?
        let solution = TasksApp.text(solution)
        let lost = lost.map(TasksApp.text).filter { !$0.isEmpty && $0 != solution }
        if !solution.isEmpty || !lost.isEmpty {
            let found: Written = try await client.call(.get, TaskArguments(id: issueKey))
            let earlier = found.task.solution.trimmingCharacters(in: .whitespacesAndNewlines)
            let all = Self.solutions(earlier, adding: solution, insteadOf: lost)
            solutions = all == earlier ? nil : all
        }
        let _: Written = try await client.call(
            .update, UpdateArguments(id: issueKey, status: "done", solution: solutions),
        )
    }

    /// What a task says of its solution, `earlier`, with `solution` as its
    /// last part, unless it ends with that already. One of `lost` that is
    /// its last part goes.
    private static func solutions(
        _ earlier: String, adding solution: String, insteadOf lost: [String],
    ) -> String {
        var kept = earlier
        // The longest one, since one text can be the end of the other.
        let last = ([solution] + lost).filter { earlier == $0 || earlier.hasSuffix("\n\n\($0)") }
            .max { $0.count < $1.count }
        if let last, last != solution {
            kept = String(kept.dropLast(last.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !kept.hasSuffix(solution) else { return kept }
        return kept.isEmpty ? solution : "\(kept)\n\n\(solution)"
    }

    /// Puts the task `issueKey` back in progress.
    func reopenIssue(_ issueKey: String) async throws {
        let _: Written = try await connected().call(
            .update, UpdateArguments(id: issueKey, status: "doing", solution: nil),
        )
    }

    /// Adds `note` as a comment of the owner's. The app marks a problem by itself.
    func addNote(_ note: IssueNote, to issueKey: String) async throws {
        let _: Written = try await connected().call(
            .comment, CommentArguments(id: issueKey, text: TasksApp.text(note.text), problem: note.isProblem),
        )
    }

    /// Whether the owner's last comment on the task is `note`. Agents may
    /// have added theirs since. The app puts "Problem: " before the text of a problem.
    func holdsNote(_ note: IssueNote, on issueKey: String) async throws -> Bool {
        let found: Written = try await connected().call(.get, TaskArguments(id: issueKey))
        let own = found.task.comments.compactMap(\.value).last { $0.kind != "agent" }
        guard let last = own?.text else { return false }
        let text = TasksApp.text(note.text)
        return note.isProblem ? last != text && last.hasSuffix(text) : last == text
    }
}

private struct UpdateArguments: Encodable {
    let id: String
    let status: String
    let solution: String?
}

private struct CommentArguments: Encodable {
    let id: String
    let text: String
    let problem: Bool
}

/// The texts of a task that this app reads.
private struct Written: Decodable {
    let task: TaskRecord

    struct TaskRecord: Decodable {
        let solution: String
        let comments: [Lossy<Comment>]
    }

    struct Comment: Decodable {
        let text: String
        /// Whose it is: `owner`, or `agent`.
        let kind: String?
    }
}
