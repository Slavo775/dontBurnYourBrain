import Foundation

// Own tasks on their way into the Tasks app, which counts each in its own
// time, and knows one that was made for it again by this app's identifier.

public extension TasksAppTracker {
    /// Makes a project named `name`, or gives the one of that name as it is.
    /// Its owner decided about that one, so it does not turn private, and one
    /// that agents in other projects see is not given for a private one.
    func makeScope(named name: String, isPrivate: Bool) async throws -> TrackerScope {
        let made: ProjectAnswer = try await connected().call(
            .addProject, ProjectArguments(name: name, isPrivate: isPrivate),
        )
        guard let scope = made.project.scope else { throw IssueTrackerError.unexpectedResponse }
        guard !isPrivate || made.project.isPrivate == true else { throw IssueTrackerError.scopeNotPrivate }
        return scope
    }

    /// The task that `task` became before, or that has its identifier, alone.
    /// Else those that took its time before, and each with its ticket or its
    /// title, open and done. With no days nothing that came with hours can be
    /// it, so it becomes a new one.
    func places(of task: MovedTask) async throws -> [TaskPlace] {
        if let own = try await own(task) {
            return try [own.place(of: task)]
        }
        var places: [TaskPlace] = []
        for holder in task.holders {
            if let found = try await record(holder) {
                try places.append(found.place(of: task))
            }
        }
        guard !task.days.isEmpty else { return places }
        for (record, hasTicket) in try await alike(task) {
            var place = try record.place(of: task)
            guard !task.holders.contains(place.issue.key) else { continue }
            place.isByTitle = !hasTicket
            places.append(place)
        }
        return places
    }

    /// Takes `task` over: as the task `key`, which gets the state and the
    /// texts it lacks, or as a new one in the project `scope`, which is done,
    /// in progress when it was worked on, or to do. A reference that is a
    /// ticket's key or an `https` address is its link, any other the first
    /// line of its text.
    ///
    /// Cut off in between, it gets what is missing the next time. One that
    /// `task` became before stays as it is there.
    func take(_ task: MovedTask, into scope: String, as key: String?) async throws -> TaskPlace {
        if let earlier = task.earlier, let found = try await record(earlier) {
            return try found.place(of: task)
        }
        let isLink = TasksApp.isLink(task.reference)
        do {
            return try await take(task, with: MovedTexts(task, isLink: isLink), into: scope, as: key)
        } catch IssueTrackerError.refused where isLink {
            // It takes no link with a key in it. From a text it leaves the key out.
            return try await take(task, with: MovedTexts(task, isLink: false), into: scope, as: key)
        }
    }

    /// The time log of the task `issueKey`, whoever wrote it.
    func time(on issueKey: String) async throws -> [TaskPlace.Stretch] {
        try await record(issueKey)?.stretches ?? []
    }
}

private extension TasksAppTracker {
    func take(
        _ task: MovedTask, with texts: MovedTexts, into scope: String, as key: String?,
    ) async throws -> TaskPlace {
        var there: MovedRecord
        let changes: MovedChanges
        if let key, let known = try await record(key), known.isNobodys {
            there = known
            changes = MovedChanges(from: known, to: texts, isDone: task.isDone)
        } else {
            there = try await made(task, with: texts, in: scope)
            // Its state is what it was made with, or what he made of it there since.
            changes = MovedChanges(from: there, to: texts, isDone: nil)
        }
        if !changes.isEmpty {
            let changed: MovedAnswer = try await connected().call(.update, changes)
            there = changed.task
        }
        return try there.place(of: task)
    }

    /// The task made for `task` in `scope`, now or before.
    ///
    /// Asked for one with days, the app itself gives one in its place that is
    /// nobody's yet: the ticket's of any project, or the title's of this one.
    /// Which one `task` is, the move decides. So while there is any of its
    /// ticket or title, the new one is made without the link, or under a
    /// title that none has. It gets both right after.
    func made(_ task: MovedTask, with texts: MovedTexts, in scope: String) async throws -> MovedRecord {
        let free = task.days.isEmpty ? [] : try await alike(task).filter(\.record.isNobodys)
        let hasTitle = free.contains { $0.record.title.isSameTitle(as: task.title) }
        let made: MovedAnswer = try await connected().call(.create, MovedArguments(
            title: hasTitle ? texts.mark + texts.title : texts.title, project: scope, status: texts.status,
            links: free.contains(where: \.hasTicket) ? nil : texts.link.map { [$0] }, brief: texts.brief,
            source: task.id.uuidString, began: task.worked?.lowerBound, ended: task.worked?.upperBound,
        ))
        return made.task
    }

    /// The tasks of all projects with the ticket of `task`, and then those
    /// with its title alone, whoever they are.
    func alike(_ task: MovedTask) async throws -> [(record: MovedRecord, hasTicket: Bool)] {
        let ticket = TasksApp.isLink(task.reference) ? TasksApp.target(of: task.reference) : nil
        var (linked, titled): ([Card], [Card]) = ([], [])
        for card in try await cards() {
            if let ticket, card.link(to: ticket) != nil {
                linked.append(card)
            } else if card.title.isSameTitle(as: task.title) {
                titled.append(card)
            }
        }
        var alike: [(record: MovedRecord, hasTicket: Bool)] = []
        for (index, card) in (linked + titled).enumerated() {
            if let record = try await record(card.id) {
                alike.append((record, index < linked.count))
            }
        }
        return alike
    }

    /// The task that `task` became when it moved before, or that has its identifier.
    func own(_ task: MovedTask) async throws -> MovedRecord? {
        if let earlier = task.earlier, let found = try await record(earlier) {
            return found
        }
        let name = task.id.uuidString
        let hits: MovedHits = try await connected().call(.search, MovedSearch(query: name, limit: 8))
        for hit in hits.hits.compactMap(\.value) {
            if let found = try await record(hit.id), found.source?.hasSuffix("/\(name)") == true {
                return found
            }
        }
        return nil
    }

    /// The task `id`, or `nil` when it is gone.
    func record(_ id: String) async throws -> MovedRecord? {
        do {
            let answer: MovedAnswer = try await connected().call(.get, TaskArguments(id: id))
            return answer.task
        } catch IssueTrackerError.notFound {
            return nil
        }
    }
}

private struct ProjectArguments: Encodable {
    let name: String
    let isPrivate: Bool

    enum CodingKeys: String, CodingKey {
        case name
        case isPrivate = "private"
    }
}

/// What a task says there.
private struct MovedTexts {
    let title: String
    /// What leads its title while it is made beside one of the same title.
    let mark: String
    let status: String
    let link: String?
    let brief: String?

    /// The texts of `task`, whose reference `isLink` or leads its text.
    init(_ task: MovedTask, isLink: Bool) {
        let text = [isLink ? "" : task.reference, task.note].filter { !$0.isEmpty }.joined(separator: "\n\n")
        title = task.title
        mark = "(\(task.id.uuidString.prefix(8))) "
        status = task.isDone ? "done" : task.days.isEmpty ? "todo" : "doing"
        link = isLink ? task.reference : nil
        brief = text.isEmpty ? nil : TasksApp.text(text)
    }
}

private struct MovedArguments: Encodable {
    let title: String
    let project: String
    let status: String
    let links: [String]?
    let brief: String?
    let source: String
    let began: String?
    let ended: String?
}

/// What a task lacks that came with a file of hours, or that was only just made.
private struct MovedChanges: Encodable {
    let id: String
    var title: String?
    var status: String?
    var brief: String?
    var links: [String]?

    enum CodingKeys: String, CodingKey {
        case id, title, status, brief
        case links = "add_links"
    }

    /// What `known` lacks of `texts`: its title, while it has the mark, its
    /// state, when one is done and the other is not as `isDone` says, or
    /// never with `nil`, its text, unless there is another one, and its link, where there is none.
    ///
    /// A file brings its tasks in as done, with no word on how they were
    /// solved. One he finished there himself stays so.
    init(from known: MovedRecord, to texts: MovedTexts, isDone: Bool?) {
        id = known.id
        if known.title.hasPrefix(texts.mark) {
            title = texts.title
        }
        let isOpen = !["done", "dropped"].contains(known.status)
        let isFromFile = known.status == "done" && known.solution?.isEmpty != false
        if let isDone, isDone ? isOpen : isFromFile {
            status = texts.status
        }
        if let text = texts.brief, text != known.brief, text.hasSuffix(known.brief ?? "") {
            brief = text
        }
        if known.links?.isEmpty != false {
            links = texts.link.map { [$0] }
        }
    }

    var isEmpty: Bool {
        title == nil && status == nil && brief == nil && links == nil
    }
}

private struct MovedSearch: Encodable {
    let query: String
    let limit: Int
}

private struct ProjectAnswer: Decodable {
    let project: ProjectRecord
}

private struct MovedHits: Decodable {
    let hits: [Lossy<Hit>]

    struct Hit: Decodable {
        let id: String
    }
}

private struct MovedAnswer: Decodable {
    let task: MovedRecord
}

/// A task with what tells whose it is, and with its time.
private struct MovedRecord: Decodable {
    let id: String
    let title: String
    let project: String?
    let status: String?
    let brief: String?
    let solution: String?
    let links: [String]?
    let source: String?
    let time: [Lossy<TimeRecord>]?

    /// Whether no app gave it an identifier of its own.
    var isNobodys: Bool {
        source?.isEmpty != false
    }

    /// Whose it is, for `task`.
    func owner(of task: MovedTask) -> TaskPlace.Owner {
        guard !isNobodys else { return .nobody }
        // The program puts the app's name before the identifier.
        return source?.hasSuffix("/\(task.id.uuidString)") == true ? .task : .another
    }

    func place(of task: MovedTask) throws(IssueTrackerError) -> TaskPlace {
        guard let key = TasksApp.key(in: id) else { throw .unexpectedResponse }
        return TaskPlace(
            issue: Issue(trackerKind: .tasksApp, key: key, title: title),
            owner: key == task.earlier ? .task : owner(of: task), scope: project, time: stretches,
        )
    }

    /// Its time.
    var stretches: [TaskPlace.Stretch] {
        (time ?? []).compactMap(\.value).map { entry in
            TaskPlace.Stretch(
                id: entry.worklogID, day: entry.day, seconds: entry.minutes * 60, isAgents: entry.isAgents,
            )
        }
    }
}
