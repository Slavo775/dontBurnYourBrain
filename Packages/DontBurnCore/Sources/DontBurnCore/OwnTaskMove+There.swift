import Foundation
import SwiftData

// Which issue there an own task is, and what of its time is there before it
// moves, as time that came there with a file of hours. None of it goes a second time.

extension OwnTaskMove {
    /// The issue that `task` is in the tracker already, or would be taken
    /// for, or `nil` when it becomes a new one, or he deleted it meanwhile.
    ///
    /// Of the chosen scope that is the one, by its ticket or its title, that
    /// has hours of its days that this app did not send. They came there with
    /// a file, so a second task would have them twice. That holds also for
    /// one that another own task is by now, since such a file held the hours
    /// of both as one task's, and for one that another app made. Or else it
    /// is the one with its ticket, while that is nobody's. A title alone says
    /// little: last month's task may have the same.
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
        guard var place = try here.first(where: { try holdsHours(of: moved, $0) }) else {
            let free = here.first { $0.owner == .nobody && !$0.isByTitle && !others.contains($0.issue.key) }
            return try (free, places.first { try holdsHours(of: moved, $0) }?.scope)
        }
        if others.contains(place.issue.key) {
            place.owner = .another
        }
        return (place, nil)
    }

    /// The project's other own tasks that are the issue `key` too, since a
    /// file brought their hours there as those of one task with `task`.
    func twins(
        of task: OwnTask, on key: String, through tracker: any IssueTracking, at now: Date,
    ) async throws -> [OwnTask] {
        let alike = ownTasks.filter { other in
            other !== task && (other.title.isSameTitle(as: task.title)
                || task.reference?.isEmpty == false && other.reference == task.reference)
        }
        var twins: [OwnTask] = []
        for other in alike where other.modelContext != nil {
            let place = try await place(of: other, through: tracker, at: now).place
            guard let place, place.issue.key == key, try holdsHours(of: moved(other, at: now), place) else { continue }
            twins.append(other)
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
