import Foundation
import SwiftData

// The time here of the tasks that move: what the plan counts, and how it is
// linked to what the tasks are in the tracker.

public extension OwnTaskMove {
    /// The days on which the tracker holds time on a task already.
    struct DaysThere: Equatable, Sendable, Identifiable {
        /// The identifier of the own task, or of the first of several that are one there.
        public let id: UUID
        /// The task's title, or the titles of all of them.
        public let title: String
        /// The days, at their midnight, oldest first.
        public let days: [Date]
    }

    /// An own task, and another scope of the tracker than the chosen one.
    struct TaskElsewhere: Equatable, Sendable {
        /// The task's title.
        public let title: String
        /// The identifier of that scope.
        public let scope: String
    }

    /// What a move would do, as counted before anything is written.
    struct Plan: Sendable {
        /// How many tasks are new there.
        public internal(set) var new = 0
        /// How many are there already.
        public internal(set) var known = 0
        /// The time that goes there, his and the agents' apart.
        public internal(set) var time = TaskTally()
        /// How many days that time is on.
        public internal(set) var days = 0
        /// The days on which a task holds time there that this app did not
        /// send, as from a file. Only what goes beyond it is in ``time``.
        public internal(set) var there: [DaysThere] = []
        /// The tasks whose ticket or title has time on their days in another
        /// scope, as from a file. That is not taken into account, so it would be there twice.
        public internal(set) var elsewhere: [TaskElsewhere] = []
        /// The tasks that an earlier move took into another scope. They stay
        /// there, and so does their time.
        public internal(set) var staying: [TaskElsewhere] = []
        /// The titles of the tasks that wait, since a block on them runs.
        public internal(set) var waiting: [String] = []
    }
}

extension OwnTaskMove {
    /// Own tasks that are one issue there, or a single one, and the time here that is theirs.
    private struct Group {
        var tasks: [OwnTask]
        let place: TaskPlace?
        /// The key of the issue they were before, when that is gone there.
        let gone: String?
    }

    /// Counts what `tracker` and the store hold at `now`.
    func plan(through tracker: any IssueTracking, at now: Date) async throws -> Plan {
        var plan = Plan()
        var groups: [Group] = []
        for task in ownTasks {
            guard task.modelContext != nil else { continue }
            guard try !isRunning(task) else {
                plan.waiting.append(task.title)
                continue
            }
            let (place, elsewhere) = try await place(of: task, through: tracker, at: now)
            try Task.checkCancellation()
            // Deleted while the tracker answered.
            guard task.modelContext != nil else { continue }
            if let elsewhere {
                plan.elsewhere.append(TaskElsewhere(title: task.title, scope: elsewhere))
            }
            if let there = place?.scope, there != scope {
                plan.staying.append(TaskElsewhere(title: task.title, scope: there))
            }
            let earlier = try record(of: task)?.issueKey
            let gone = place?.issue.key == earlier ? nil : earlier
            let same = groups.firstIndex { group in
                place.map { $0.issue.key == group.place?.issue.key } ?? (gone != nil && gone == group.gone)
            }
            if let same {
                groups[same].tasks.append(task)
            } else {
                groups.append(Group(tasks: [task], place: place, gone: gone))
            }
            // One that goes with another, or is there, makes no new one.
            plan.new += place == nil && same == nil ? 1 : 0
            plan.known += place == nil && same == nil ? 0 : 1
        }
        try count(groups, into: &plan, at: now)
        return plan
    }

    /// Adds the time of `groups` to `plan`, as it stands at `now`.
    private func count(_ groups: [Group], into plan: inout Plan, at now: Date) throws {
        var days: Set<Date> = []
        for var group in groups {
            group.tasks.removeAll { $0.modelContext == nil }
            guard let first = group.tasks.first else { continue }
            var there: Set<Date> = []
            for piece in try pieces(of: group, at: now) {
                if piece.isThere {
                    there.insert(piece.day)
                }
                guard piece.seconds > 0 else { continue }
                plan.time.add(TimeInterval(piece.seconds), isAgents: piece.isAgents)
                days.insert(piece.day)
            }
            if !there.isEmpty {
                let titles = group.tasks.map(\.title).reduce(into: [String]()) { titles, title in
                    if !titles.contains(title) {
                        titles.append(title)
                    }
                }
                plan.there.append(DaysThere(
                    id: first.id, title: titles.joined(separator: ", "), days: there.sorted(),
                ))
            }
        }
        plan.days = days.count
    }

    /// Every link of the project's entries and blocks to `task`. One of
    /// another project, whose tracker this is not, keeps its task.
    func links(to task: OwnTask) throws -> [IssueLink] {
        try links(on: (task.id.uuidString, .ownTasks))
    }

    /// Whether a block on `task` is open, or an entry of it runs, so its time still changes.
    func isRunning(_ task: OwnTask) throws -> Bool {
        try isRunning(links(to: task))
    }

    /// `task` as it goes to the tracker, with the days it was worked on until
    /// `now`, the issue it was before, and those that took its time before.
    /// With `twins`, which are one with it there, it has the notes of all and is done once all are.
    func moved(_ task: OwnTask, with twins: [OwnTask] = [], at now: Date) throws -> MovedTask {
        let all = [task] + twins.filter { $0.modelContext != nil }
        let earlier = try record(of: task)?.issueKey
        let names = all.map { ($0.id.uuidString, TrackerKind.ownTasks) }
            + [earlier].compactMap(\.self).map { ($0, account.kind) }
        let days = try parts(on: names, at: now).map {
            MovedTask.Day(name: name(of: $0.day), isAgents: $0.source == .fromAI)
        }
        let notes = all.map(\.note).reduce(into: [String]()) { notes, note in
            if !note.isEmpty, !notes.contains(note) {
                notes.append(note)
            }
        }
        return try MovedTask(
            id: task.id, title: task.title, reference: task.reference ?? "", note: notes.joined(separator: "\n\n"),
            isDone: all.allSatisfy { $0.state == .done }, days: Set(days), earlier: earlier,
            holders: holders(of: [task]),
        )
    }

    /// Links the time of `task` here to `place`, the issue it is in the
    /// tracker: its entries, its blocks and the time accepted for it, and the
    /// same of the issue it was before, when that is gone there. Keeps which
    /// issue it is, and what the tracker holds of each day already. Saves it all at once.
    func link(_ task: OwnTask, to place: TaskPlace, at now: Date) throws {
        let gone = try [record(of: task)?.issueKey].compactMap(\.self).filter { $0 != place.issue.key }
        let earlier: [(key: String, kind: TrackerKind)] = [(task.id.uuidString, .ownTasks)]
            + gone.map { ($0, account.kind) }
        // Read while each entry still names what it did in the store.
        let days = try Set(parts(on: earlier + [(place.issue.key, account.kind)], at: now).map(\.day))
        for link in try earlier.flatMap(links(on:)) {
            try link.entry?.link(place.issue, from: account)
            try link.block?.link(place.issue, from: account)
        }
        try moveAccepted(from: earlier.map(\.key), to: place.issue.key)
        try moveChanges(from: gone, to: place.issue.key)
        try keep(task, as: place.issue.key, from: gone)
        try keepCopies(of: task, on: place.issue.key, at: now)
        let there = try Dictionary(grouping: timeThere(on: place), by: \.day)
        for day in days {
            guard let stretches = there[name(of: day)] else { continue }
            let review = try TimeReview(
                day: day, in: context, now: now, calendar: calendar, writesSince: writesSince,
                keepsTime: { $0.kind.capabilities.contains(.keepTime) },
            )
            let row = review.rows.first { $0.project.id == project.id && $0.issue?.key == place.issue.key }
            try row?.count(stretches, in: context)
        }
        try context.save()
    }

    /// The days with time on `keys`, the tracker's, oldest first.
    func days(on keys: Set<String>, at now: Date) throws -> [Date] {
        try Set(parts(on: keys.map { ($0, account.kind) }, at: now).map(\.day)).sorted()
    }

    // MARK: - Private

    /// The time on a task of one day and one kind.
    private struct Piece {
        let day: Date
        let isAgents: Bool
        /// The seconds that are left to bring.
        let seconds: Int
        /// Whether the tracker holds some of it that this app did not send.
        let isThere: Bool
    }

    /// The time on `group` by day and kind, with that on the issue it is
    /// there, where an earlier move left it, less what is there. None of a
    /// day whose row he left out.
    private func pieces(of group: Group, at now: Date) throws -> [Piece] {
        let place = group.place
        let keys = [place?.issue.key].compactMap(\.self)
        let names = group.tasks.map { ($0.id.uuidString, TrackerKind.ownTasks) }
            + (keys + [group.gone].compactMap(\.self)).map { ($0, account.kind) }
        let byDay = try Dictionary(grouping: parts(on: names, at: now)) {
            DayKind(day: $0.day, isAgents: $0.source == .fromAI)
        }
        let pushes = try keys.flatMap(pushes(for:))
        let leftOut = try Set(keys.flatMap(changes(for:)).filter(\.isLeftOut).map(\.day))
        let there = try place.map(timeThere(on:)) ?? []
        let copies = try group.tasks.flatMap(copies(of:)).filter { $0.worklogID != nil && keys.contains($0.issueKey) }
        return byDay.compactMap { slot, parts in
            guard !leftOut.contains(slot.day) else { return nil }
            let sent = TimeReview.Sent(
                pushes.first { $0.day == slot.day && $0.isAgents == slot.isAgents }, among: [account],
            )
            // As the review and the report count it, the whole minutes of each entry.
            let copied = copies.filter { $0.day == slot.day && $0.isAgents == slot.isAgents }
            let whole = Int(parts.reduce(0) { $0 + $1.length }) - copied.reduce(0) { $0 + $1.sentSeconds }
            let held = there.filter { $0.day == name(of: slot.day) && $0.isAgents == slot.isAgents }
            let elsewhere = sent.elsewhere(in: held, of: whole)
            return Piece(
                day: slot.day, isAgents: slot.isAgents, seconds: max(0, whole - sent.sentSeconds - elsewhere),
                isThere: elsewhere > 0,
            )
        }
    }

    private struct DayKind: Hashable {
        let day: Date
        let isAgents: Bool
    }

    /// The issue of the account that `task` became when it moved before, or `nil`.
    private func record(of task: OwnTask) throws -> MovedOwnTask? {
        let (taskID, accountID) = (task.id, account.id)
        // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
        return try context.fetch(FetchDescriptor<MovedOwnTask>(
            predicate: #Predicate { $0.taskID == taskID && $0.trackerAccountID == accountID },
        )).first
    }

    /// Keeps that `task` is the issue `key` now, and with it each task that
    /// was one of `gone` too, since all their time names `key`.
    private func keep(_ task: OwnTask, as key: String, from gone: [String]) throws {
        let accountID = account.id
        for record in try context.fetch(FetchDescriptor<MovedOwnTask>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )) where gone.contains(record.issueKey) {
            record.issueKey = key
        }
        if try record(of: task) == nil {
            context.insert(MovedOwnTask(taskID: task.id, trackerAccountID: accountID, issueKey: key))
        }
    }

    /// Every link of the project's entries and blocks to `issue`, an own task
    /// or an issue of the account.
    private func links(on issue: (key: String, kind: TrackerKind)) throws -> [IssueLink] {
        try IssueLink.links(to: issue.key, of: issue.kind, in: context).filter { link in
            (link.entry?.project ?? link.block?.project)?.id == project.id
                && (!issue.kind.hasAccounts || link.trackerAccount?.id == account.id)
        }
    }

    private func isRunning(_ links: [IssueLink]) -> Bool {
        links.contains { link in
            link.block?.state == .running || link.entry.map { $0.end == nil } == true
        }
    }

    /// The time of the project that names one of `issues`, by day, earliest first.
    func parts(on issues: [(key: String, kind: TrackerKind)], at now: Date) throws -> [OwnTaskPart] {
        guard project.isTimeTracked else { return [] }
        return try OwnTaskPart.parts(
            of: issues.flatMap(links(on:)).compactMap(\.entry), issues.flatMap { try accepted(for: $0.key) }, now: now,
            calendar: calendar,
        )
    }

    /// The time accepted for `key`, an own task or an issue of the account.
    private func accepted(for key: String) throws -> [AcceptedProposal] {
        let projectID = project.id
        let accountID = UUID(uuidString: key) == nil ? account.acceptedID : nil
        return try context.fetch(FetchDescriptor<AcceptedProposal>(
            predicate: #Predicate { $0.projectID == projectID && $0.issueKey == key },
        )).filter { $0.trackerAccountID == accountID }
    }

    /// Moves the time accepted for `keys` to the issue `key`: one acceptance a
    /// day, as accepting twice makes one.
    private func moveAccepted(from keys: [String], to key: String) throws {
        var held = try Dictionary(accepted(for: key).map { ($0.day, $0) }) { first, _ in first }
        for own in try keys.flatMap(accepted(for:)) {
            if let other = held[own.day] {
                other.minutes = min(other.minutes + own.minutes, Int(TimeReview.maximumTime / 60))
                other.start = min(other.start, own.start)
                context.delete(own)
            } else {
                own.issueKey = key
                own.trackerAccountID = account.acceptedID
                held[own.day] = own
            }
        }
    }

    /// Moves what he changed in the rows of `keys`, which are gone there, to
    /// the issue `key`, and forgets what was sent to them.
    private func moveChanges(from keys: [String], to key: String) throws {
        var held = try Set(changes(for: key).map(\.day))
        for change in try keys.flatMap(changes(for:)) {
            if held.insert(change.day).inserted {
                change.issueKey = key
            } else {
                context.delete(change)
            }
        }
        for push in try keys.flatMap(pushes(for:)) {
            context.delete(push)
        }
    }

    func pushes(for key: String) throws -> [WorklogPush] {
        let projectID = project.id
        return try context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.projectID == projectID && $0.issueKey == key },
        ))
    }

    private func changes(for key: String) throws -> [ReviewChange] {
        let (projectID, key) = (project.id, Optional(key))
        return try context.fetch(FetchDescriptor<ReviewChange>(
            predicate: #Predicate { $0.projectID == projectID && $0.issueKey == key },
        ))
    }

    /// `day` as the tracker names it, such as `2026-12-26`.
    func name(of day: Date) -> String {
        day.formatted(EntryExport.dayFormat(calendar.timeZone))
    }
}
