import Foundation

// The Tasks app's hours. A worklog is one entry of a task's time log, which
// holds a day, the time of day it started, whole minutes and a note of one
// line. Its number, such as `h3`, is unique within its task, but once the
// newest entry is removed, the next one gets its number again. So a worklog's
// id is the number with the entry's day and whose time it is, see
// ``TimeRecord/worklogID``, and another entry never passes for it.

public extension TasksAppTracker {
    /// Adds `draft` to the task `issueKey`, as the owner's time or as
    /// agents'. The same day, start and minutes of the same one are never
    /// written twice there, so an add whose answer was lost may be sent again.
    func addWorklog(_ draft: WorklogDraft, to issueKey: String) async throws -> Worklog {
        let stretch = Stretch(draft)
        let made: EntryAnswer = try await connected().call(.logTime, LogArguments(
            id: Self.taskKey(issueKey), minutes: stretch.minutes, day: stretch.day, start: stretch.start,
            note: TasksApp.note(draft.comment), isAgents: draft.isAgents,
        ))
        return try made.worklog()
    }

    /// Changes the entry `id` to `seconds` and `comment`. Its day and start stay.
    func updateWorklog(_ id: String, on issueKey: String, seconds: Int, comment: String) async throws -> Worklog {
        let changed: EntryAnswer = try await connected().call(.editTime, EditArguments(
            id: Self.taskKey(issueKey), entry: TimeRecord.number(in: id), minutes: seconds / 60,
            note: TasksApp.note(comment),
        ))
        return try changed.worklog()
    }

    /// Removes the entry `id`.
    func removeWorklog(_ id: String, from issueKey: String) async throws {
        let _: Done = try await connected().call(
            .editTime, EditArguments(id: Self.taskKey(issueKey), entry: TimeRecord.number(in: id), remove: true),
        )
    }

    /// The entry `id`, or `nil` when it was removed there, or its task was.
    func worklog(_ id: String, on issueKey: String) async throws -> Worklog? {
        try await entries(of: issueKey).first { $0.worklogID == id }?.worklog()
    }

    /// The entry that adding `draft` made: the owner's or the agents' with
    /// its day, start and minutes, or `nil` when there is none. The two of a
    /// row can have all three the same.
    func worklog(matching draft: WorklogDraft, on issueKey: String, besides ids: Set<String>) async throws -> Worklog? {
        let stretch = Stretch(draft)
        return try await entries(of: issueKey).first { entry in
            entry.isAgents == draft.isAgents && entry.day == stretch.day && entry.start == stretch.start
                && entry.minutes == stretch.minutes && !ids.contains(entry.worklogID)
        }?.worklog(wasThere: true)
    }
}

private extension TasksAppTracker {
    /// The time log of the task `issueKey`, or no entry when the task is gone.
    func entries(of issueKey: String) async throws -> [TimeRecord] {
        do {
            let found: TimeAnswer = try await connected().call(.get, TaskArguments(id: Self.taskKey(issueKey)))
            return found.task.time.compactMap(\.value)
        } catch IssueTrackerError.notFound {
            return []
        }
    }

    /// `issueKey` as a task's number. Any other key, as one an agent reported
    /// from a ticket, names no task: ``IssueTrackerError/notFound``.
    static func taskKey(_ issueKey: String) throws(IssueTrackerError) -> String {
        guard let key = TasksApp.key(in: issueKey) else { throw .notFound }
        return key
    }
}

/// A draft as the Tasks app writes a stretch of time: on the clock of the
/// draft's time zone, in whole minutes.
struct Stretch {
    let day: String
    let start: String
    let minutes: Int

    init(_ draft: WorklogDraft) {
        day = draft.start.formatted(EntryExport.dayFormat(draft.timeZone))
        let time = Date.ISO8601FormatStyle(timeZone: draft.timeZone).time(includingFractionalSeconds: false)
        // Without the seconds, which it does not keep.
        start = String(draft.start.formatted(time).prefix(5))
        minutes = draft.seconds / 60
    }
}

// What the app sends with a call about hours and reads of its answer.

private struct LogArguments: Encodable {
    let id: String
    let minutes: Int
    let day: String
    let start: String
    let note: String
    let isAgents: Bool

    enum CodingKeys: String, CodingKey {
        case id, minutes, day, start, note
        case isAgents = "ai"
    }
}

private struct EditArguments: Encodable {
    let id: String
    let entry: String
    var minutes: Int?
    var note: String?
    var remove: Bool?
}

/// One entry of a task's time log.
struct TimeRecord: Decodable {
    let id: String
    let day: String
    let start: String?
    let minutes: Int
    let kind: String
    let note: String?

    /// Whether it is an agent's time, and not the owner's.
    var isAgents: Bool {
        kind != "owner"
    }

    /// The entry as this app names it, such as `h3@2026-01-15`, or
    /// `h3@2026-01-15@agent` for time that is not the owner's.
    var worklogID: String {
        "\(id)@\(day)" + (isAgents ? "@agent" : "")
    }

    /// The entry's number there, of the worklog `id`.
    static func number(in id: String) -> String {
        String(id.prefix { $0 != "@" })
    }

    func worklog(wasThere: Bool = false) -> Worklog {
        Worklog(id: worklogID, seconds: minutes * 60, comment: note ?? "", wasThere: wasThere)
    }

    /// The entry the program keeps now, once its number and its day have the
    /// shape of one, and whether an add found it there instead of making it.
    func checkedWorklog(wasThere: Bool) throws(IssueTrackerError) -> Worklog {
        guard id.wholeMatch(of: /h[0-9]{1,9}/) != nil, minutes > 0,
              day.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil
        else { throw .unexpectedResponse }
        return worklog(wasThere: wasThere)
    }
}

private struct EntryAnswer: Decodable {
    let entry: TimeRecord
    /// Whether an add found the entry instead of making it. Only an add says so.
    let existed: Bool?

    func worklog() throws(IssueTrackerError) -> Worklog {
        try entry.checkedWorklog(wasThere: existed == true)
    }
}

/// The answer to a removal, of which nothing is read.
private struct Done: Decodable {}

private struct TimeAnswer: Decodable {
    let task: Hours

    struct Hours: Decodable {
        let time: [Lossy<TimeRecord>]
    }
}
