import Foundation

// Time on work that the Tasks app knows nothing of, such as a ticket of
// Jira's: the task that keeps it is found or made there first.

public extension TasksAppTracker {
    /// Adds `draft` to the task `issueKey`, or, when there is none or it was
    /// deleted there, to the one of the project `scope` that has the topic's
    /// ticket, or its title. There is one after that: made in progress when
    /// there was none. Meetings and time for nothing in particular each have
    /// one task in the project.
    ///
    /// The app itself would take a ticket's task in any project, so a ticket
    /// is looked for here, in the one he chose, and its task is made there.
    func addWorklog(
        _ draft: WorklogDraft, for topic: TimeTopic, onto issueKey: String?, in scope: String,
    ) async throws -> CopiedWorklog {
        if let issueKey {
            do {
                return try await CopiedWorklog(issueKey: issueKey, worklog: addWorklog(draft, to: issueKey))
            } catch IssueTrackerError.notFound {
                // Deleted there, so the time finds another task.
            }
        }
        if let link = topic.link, let key = try await task(of: link, titled: topic.title, in: scope) {
            return try await CopiedWorklog(issueKey: key, worklog: addWorklog(draft, to: key))
        }
        let stretch = Stretch(draft)
        let made: TopicAnswer = try await connected().call(.logTime, TopicArguments(
            project: scope, title: topic.title.isEmpty ? nil : topic.title, isMeeting: topic.isMeetings,
            minutes: stretch.minutes, day: stretch.day, start: stretch.start, note: TasksApp.note(draft.comment),
            isAgents: draft.isAgents,
        ))
        guard let key = TasksApp.key(in: made.task.id) else { throw IssueTrackerError.unexpectedResponse }
        return try CopiedWorklog(issueKey: key, worklog: made.entry.checkedWorklog(wasThere: made.existed == true))
    }

    /// The entry that adding `draft` for `topic` made, on the task it may
    /// have gone to: `issueKey`, or one of the project `scope` with the
    /// topic's ticket or its title. The app names the tasks of meetings and
    /// of the rest itself, so for these it is any without a link that has the
    /// entry with its note.
    func worklog(
        matching draft: WorklogDraft, for topic: TimeTopic, onto issueKey: String?, in scope: String,
    ) async throws -> CopiedWorklog? {
        if let issueKey, let worklog = try await worklog(matching: draft, on: issueKey, besides: []) {
            return CopiedWorklog(issueKey: issueKey, worklog: worklog)
        }
        let (ticket, note) = (topic.link.map(TasksApp.target), TasksApp.note(draft.comment))
        for card in try await cards(in: scope) {
            let isNamed = ticket.map { card.link(to: $0) != nil } == true || card.title.isSameTitle(as: topic.title)
            guard topic.title.isEmpty ? card.links?.isEmpty != false : isNamed, let key = TasksApp.key(in: card.id),
                  let worklog = try await worklog(matching: draft, on: key, besides: []),
                  !topic.title.isEmpty || worklog.comment == note
            else { continue }
            return CopiedWorklog(issueKey: key, worklog: worklog)
        }
        return nil
    }
}

private extension TasksAppTracker {
    /// The task of the project `scope` that has the ticket `link`, open or
    /// done, or else a new one named `title`. `nil` when the app takes no
    /// such link, as one with a key in it.
    func task(of link: String, titled title: String, in scope: String) async throws -> String? {
        let ticket = TasksApp.target(of: link)
        if let known = try await cards(in: scope).first(where: { $0.link(to: ticket) != nil }) {
            return TasksApp.key(in: known.id)
        }
        do {
            let made: TicketAnswer = try await connected().call(
                .create, TicketArguments(title: title, project: scope, links: [link]),
            )
            return TasksApp.key(in: made.task.id)
        } catch IssueTrackerError.refused {
            return nil
        }
    }
}

// What the app sends with these calls and reads of an answer.

/// A stretch of time with what it was for, in place of a task's number.
private struct TopicArguments: Encodable {
    let project: String
    let title: String?
    let isMeeting: Bool
    let minutes: Int
    let day: String
    let start: String
    let note: String
    let isAgents: Bool

    enum CodingKeys: String, CodingKey {
        case project, title, minutes, day, start, note
        case isMeeting = "meeting"
        case isAgents = "ai"
    }
}

private struct TicketArguments: Encodable {
    let title: String
    let project: String
    let links: [String]
    let status = "doing"
}

/// An entry, whether it was there already, and the task that holds it.
private struct TopicAnswer: Decodable {
    let entry: TimeRecord
    let existed: Bool?
    let task: TicketTask
}

private struct TicketAnswer: Decodable {
    let task: TicketTask
}

private struct TicketTask: Decodable {
    let id: String
}
