import Foundation
import SwiftData

// Which issue there an own task is, and what of its time is there before it
// moves: time that came there from elsewhere, as with a file of hours, and
// time that this app wrote there beside the project's own tracker, see
// ``TimeCopy``. None of it goes a second time.

extension OwnTaskMove {
    /// The issue that `task` is in the tracker already, or would be taken
    /// for, or `nil` when it becomes a new one, or he deleted it meanwhile.
    ///
    /// Of the chosen scope that is the one that took its time before. Or it
    /// is the one, by its ticket or its title, that has hours of its days
    /// that this app did not write. They came there with a file, so a second
    /// task would have them twice. Both hold also for one that another own
    /// task is by now, since such a file held the hours of both as one
    /// task's, and for one that another app made. Or else it is the one with
    /// its ticket, while that is nobody's, and took no other own task's time.
    /// A title alone says little: last month's task may have the same.
    ///
    /// Nothing of another scope is taken. When such hours are only in one, `elsewhere` is that scope.
    func place(
        of task: OwnTask, through tracker: any IssueTracking, at now: Date,
    ) async throws -> (place: TaskPlace?, elsewhere: String?) {
        let moved = try moved(task, at: now)
        let places = try await tracker.places(of: moved)
        guard task.modelContext != nil else { return (nil, nil) }
        if let own = places.first(where: { $0.owner == .task }) {
            return (own, nil)
        }
        let others = try keys(ofOthersThan: task)
        let here = places.filter { scope != nil && $0.scope == scope }
        let holder = here.first { moved.holders.contains($0.issue.key) }
        guard var place = try holder ?? here.first(where: { try holdsHours(of: moved, $0) }) else {
            let taken = try others.union(holders(of: ownTasks))
            let free = here.first { $0.owner == .nobody && !$0.isByTitle && !taken.contains($0.issue.key) }
            return try (free, places.first { try holdsHours(of: moved, $0) }?.scope)
        }
        if others.contains(place.issue.key) {
            place.owner = .another
        }
        return (place, nil)
    }

    /// The project's other own tasks that are the issue `key` too, since it
    /// took their time, or a file brought their hours there as those of one task with `task`.
    func twins(
        of task: OwnTask, on key: String, through tracker: any IssueTracking, at now: Date,
    ) async throws -> [OwnTask] {
        let alike = try ownTasks.filter { other in
            try other !== task && (other.title.isSameTitle(as: task.title) || holders(of: [other]).contains(key)
                || task.reference?.isEmpty == false && other.reference == task.reference)
        }
        var twins: [OwnTask] = []
        for other in alike where other.modelContext != nil {
            guard let place = try await place(of: other, through: tracker, at: now).place, place.issue.key == key
            else { continue }
            let moved = try moved(other, at: now)
            if try moved.holders.contains(key) || holdsHours(of: moved, place) {
                twins.append(other)
            }
        }
        return twins
    }

    /// Whether `place` has time on a day of `task`, his or the agents' as that
    /// is here, that this app did not send.
    func holdsHours(of task: MovedTask, _ place: TaskPlace) throws -> Bool {
        try timeThere(on: place).contains { task.days.contains(MovedTask.Day(name: $0.day, isAgents: $0.isAgents)) }
    }

    /// The time that `place` holds and this app did not send, for no project.
    func timeThere(on place: TaskPlace) throws -> [TaskPlace.Stretch] {
        try sender.fromElsewhere(place.time, on: place.issue.key, in: account.id)
    }

    /// The issues of the account that the other own tasks, of any project,
    /// became when they moved. None of one that he deleted since.
    private func keys(ofOthersThan task: OwnTask) throws -> Set<String> {
        let (accountID, taskID) = (account.id, task.id)
        let tasks = try Set(context.fetch(FetchDescriptor<OwnTask>()).map(\.id))
        let records = try context.fetch(FetchDescriptor<MovedOwnTask>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.taskID != taskID },
        ))
        return Set(records.filter { tasks.contains($0.taskID) }.map(\.issueKey))
    }

    /// The scope there that takes the project's time already, or `nil` for none.
    func copiedScope() throws -> String? {
        try TimeCopyRoster.place(
            of: project, in: account, among: context.fetch(FetchDescriptor<TimeCopyPlace>()),
        )?.scope
    }

    /// What was written there of the time on `task`, the latest day first.
    func copies(of task: OwnTask) throws -> [TimeCopy] {
        let (projectID, accountID, key) = (project.id, account.id, task.id.uuidString)
        return try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate {
                $0.projectID == projectID && $0.trackerAccountID == accountID && $0.topicKey == key
            },
            sortBy: [SortDescriptor(\.day, order: .reverse)],
        ))
    }

    /// The keys of the issues that took the time on `tasks`, the one of the latest day of each first.
    func holders(of tasks: [OwnTask]) throws -> [String] {
        try tasks.flatMap(copies(of:)).map(\.issueKey).reduce(into: []) { keys, key in
            if !key.isEmpty, !keys.contains(key) {
                keys.append(key)
            }
        }
    }

    /// Takes back what was written of `task` elsewhere than on `place`, as
    /// after the project's time went to another scope, so its days go to that
    /// one. On `place` too, for a day that another task which is one with it
    /// there has a worklog for already: that one gets the time of both.
    ///
    /// Gives `place` with the time that is there after it. What can't be
    /// taken back, as he changed it there by hand, stays and counts as there.
    func takeBackCopies(of task: OwnTask, besides place: TaskPlace) async throws -> TaskPlace {
        var place = place
        let key = place.issue.key
        for copy in try copies(of: task) {
            // Gone while the tracker answered.
            guard copy.modelContext != nil else { continue }
            let isHere = copy.issueKey == key
            guard let id = copy.worklogID, try !isHere || isTaken(copy, on: key) else { continue }
            let isGone = try await sender.takeBack(copy, from: account)
            try sender.save()
            if isGone, isHere {
                place.time.removeAll { $0.id == id }
            }
            guard !isGone, copy.modelContext != nil else { continue }
            if let failure = copy.failure, !failure.isOfOneRow {
                throw failure
            }
            if !isHere {
                place.time.append(TaskPlace.Stretch(
                    id: "\(copy.issueKey) \(id)", day: name(of: copy.day), seconds: copy.sentSeconds,
                    isAgents: copy.isAgents,
                ))
            }
        }
        return place
    }

    /// Whether a row of the project has a worklog on `key` for the day and the kind of `copy` already.
    private func isTaken(_ copy: TimeCopy, on key: String) throws -> Bool {
        try pushes(for: key).contains {
            $0.day == copy.day && $0.isAgents == copy.isAgents && $0.mayHoldWorklog
        }
    }

    /// Keeps what was written of `task` on the issue `key` as sent at `now`,
    /// one worklog for each day and kind, and saves nothing. What is left
    /// beside that counts as there from elsewhere.
    func keepCopies(of task: OwnTask, on key: String, at now: Date) throws {
        for copy in try copies(of: task) {
            if copy.issueKey == key, let id = copy.worklogID, try !isTaken(copy, on: key) {
                // One without a worklog only says why a try failed, or what is there from elsewhere.
                let known = try pushes(for: key).first { $0.day == copy.day && $0.isAgents == copy.isAgents }
                let push = known ?? sender.insertedPush(
                    day: copy.day, projectID: project.id, key: key, accountID: account.id, isAgents: copy.isAgents,
                )
                push.trackerAccountID = account.id
                push.adopt(Worklog(id: id, seconds: copy.sentSeconds, comment: copy.sentComment))
                (push.triedSeconds, push.triedComment) = (copy.triedSeconds, copy.triedComment)
                push.sentStart = copy.sentStart
                push.trackedSeconds = copy.isAgents ? 0 : copy.sentSeconds
                push.isCommentOffered = true
                push.sentAt = now
            }
            context.delete(copy)
        }
    }
}

extension TimeReview.Sent {
    /// The seconds this app sent of the part.
    var sentSeconds: Int {
        seconds - elsewhere
    }

    /// How much of `whole`, the seconds of the part here, is there in
    /// `stretches`, which this app did not send: what was not sent of it, as
    /// far as they reach. What was found there before stays found, so time
    /// that comes later goes there.
    func elsewhere(in stretches: [TaskPlace.Stretch], of whole: Int) -> Int {
        min(stretches.reduce(0) { $0 + $1.seconds }, max(elsewhere, whole - sentSeconds))
    }
}

extension TimeReview.Row {
    /// Keeps how much of each part its tracker holds in `stretches`, that
    /// day's time there which this app did not send, and saves nothing.
    func count(_ stretches: [TaskPlace.Stretch], in context: ModelContext) throws {
        guard let account, let key = issue?.key else { return }
        for part in parts {
            let held = part.sent.elsewhere(in: stretches.filter { $0.isAgents == part.isAgents }, of: part.whole)
            guard held > 0 else { continue }
            let push = part.sent.push ?? {
                let push = WorklogPush(
                    day: day, projectID: project.id, issueKey: key, trackerAccountID: account.id,
                    isAgents: part.isAgents,
                )
                context.insert(push)
                return push
            }()
            push.elsewhereSeconds = held
        }
    }
}
