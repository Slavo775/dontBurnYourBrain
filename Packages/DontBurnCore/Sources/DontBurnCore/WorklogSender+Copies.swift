import Foundation
import SwiftData

// The time of projects that is also written to a second tracker, see
// ``TimeCopyPlace``, by itself and by the rules of what goes by itself.

extension WorklogSender {
    /// Brings the copies of `days` up to date, and those of each older day
    /// that still waits, see ``TimeCopyRoster/daysToCopy(with:to:now:calendar:)``,
    /// each project's from the day he switched it on, with the time `now`
    /// gives. It is part of ``write(_:since:calendar:at:)``.
    ///
    /// Each stretch is worked out from the store as it is then, and saved as
    /// soon as it is written. One that was changed or removed there by hand is
    /// left as it is, and says so. A failure stays on its record, and one
    /// that is not about one stretch alone ends the call. The days then wait,
    /// however old they are by the next one. A day kept at another midnight
    /// is left out, see ``TimeReview/isKeptAtOtherMidnight(_:in:calendar:)``.
    ///
    /// An add to an issue there whose answer was lost, as before the account
    /// was removed and connected again, is looked for before its day is
    /// written. While its issue alone can't be read, its time is not copied
    /// and its day waits, and the rest goes on.
    ///
    /// The copies of a project whose own tracker holds them by now are only
    /// taken back, on the days `own`, see ``ownCopyDays(_:calendar:at:)``.
    ///
    /// What is taken back goes first, for all projects: the tracker keeps a
    /// stretch once, so one that is for something else now would only be
    /// given back, and be gone with its old record.
    func copy(_ days: [Date], own: Set<Date>, calendar: Calendar, at now: () -> Date) async throws {
        let places = try context.fetch(FetchDescriptor<TimeCopyPlace>())
        let waiting = TimeCopyRoster.daysToCopy(with: days, to: places, now: now(), calendar: calendar)
        // Nothing else looks at such a day again, so a quit on the way must not lose it.
        if let oldest = waiting.last, !TimeReview.isLookedAt(oldest, now: now(), calendar: calendar) {
            try keep(places, waitingSince: oldest)
        }
        let all = own.union(waiting).sorted(by: >)
        var unknown: [PersistentIdentifier: Date] = [:]
        for day in all where try !TimeReview.isKeptAtOtherMidnight(day, in: context, calendar: calendar) {
            // Reads a day at a time, so months of them never hold up the window.
            await Task.yield()
            guard try await copy(day, to: places, besides: &unknown, calendar: calendar, at: now) else {
                if let oldest = waiting.last {
                    try keep(places, waitingSince: oldest)
                }
                return
            }
        }
        ownCopyDaysLeft = []
        // Today goes on, and a quit may come before the next change is written.
        if let today = waiting.first {
            let oldest = min(today, unknown.values.min() ?? today)
            try keep(places) { max($0.since, oldest) }
        }
    }

    /// The days whose copies are in the project's own tracker by now and may
    /// hold too much: those of `days`, those left by a write that ended early,
    /// and those that could not be taken back.
    ///
    /// The records alone tell, so it is no matter when and where to he had the
    /// time copied, or whether it still was. All of them take a look at each
    /// day that was ever copied, so that is done once after the app started,
    /// and again once a project's tracker changed or after ``lookAgain()``.
    func ownCopyDays(_ days: [Date], calendar: Calendar, at now: () -> Date) async throws -> Set<Date> {
        let owners = try context.fetch(FetchDescriptor<Project>()).reduce(into: [UUID: UUID]()) { owners, project in
            guard project.isTimeTracked, let account = project.trackerAccount,
                  account.kind.capabilities.contains(.keepAnyTime)
            else { return }
            owners[project.id] = account.id
        }
        let looksAtAll = owners != lookedAtCopies
        guard !owners.isEmpty else {
            (lookedAtCopies, ownCopyDaysLeft) = ([:], [])
            return []
        }
        let copies = try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate { looksAtAll || $0.failureRaw != nil || days.contains($0.day) },
        )).filter { owners[$0.projectID] == $0.trackerAccountID }
        // One he changed there by hand is left as it is, so it is not asked for over and over.
        ownCopyDaysLeft.formUnion(copies.filter {
            days.contains($0.day) || $0.failure != nil && !$0.isChangedThere
        }.map(\.day))
        if looksAtAll {
            for day in Set(copies.map(\.day)).subtracting(ownCopyDaysLeft) {
                // Reads a day at a time, as the copies do, and makes way for his click.
                await Task.yield()
                guard !isWaitedFor else { throw WorklogSenderError.busy }
                let log = try DayLog(day: day, in: context, now: now(), calendar: calendar)
                if try TimeCopyDay.read(log, to: [], in: context).contains(where: \.isLeft) {
                    ownCopyDaysLeft.insert(day)
                }
            }
            lookedAtCopies = owners
        }
        return ownCopyDaysLeft
    }

    /// Keeps that the copies of `days` wait, since nothing got through, as ``copy(_:own:calendar:at:)`` does.
    func leaveCopies(of days: [Date], calendar: Calendar, now: Date) throws {
        let places = try context.fetch(FetchDescriptor<TimeCopyPlace>())
        let days = TimeCopyRoster.daysToCopy(with: days, to: places, now: now, calendar: calendar)
        if let oldest = days.last {
            try keep(places, waitingSince: oldest)
        }
    }

    /// Learns what became of `copy`, an add whose answer was lost, by looking
    /// for it in `account`'s tracker. It is not sent again: he may not want
    /// it there any longer. Returns whether that is known now, and `copy`
    /// holds no worklog when it is not there. If not, `copy` keeps why.
    func settle(_ copy: TimeCopy, in account: TrackerAccount) async throws -> Bool {
        guard copy.isOutcomeUnknown else { return true }
        let (draft, topic, scope) = (copy.draft(in: timeZone), TimeTopic(of: copy), copy.scope)
        let (accountID, known) = try (account.id, issueKey(of: copy))
        switch await answer(while: [copy, account], to: { () -> CopiedWorklog? in
            let found = try await tracker(for: account).worklog(matching: draft, for: topic, onto: known, in: scope)
            return try found.flatMap {
                try takes($0.worklog, from: draft.start, on: $0.issueKey, in: accountID) ? $0 : nil
            }
        }) {
        case let .success(found?):
            copy.issueKey = found.issueKey
            copy.keep(found.worklog, asked: draft.comment)
            return true
        case .success(nil):
            (copy.isOutcomeUnknown, copy.failure) = (false, nil)
            copy.keepTopic(nil)
            return true
        case let .failure(error):
            copy.fail(WorklogFailure(error))
            return false
        case nil: return false
        }
    }

    /// Takes `copy` back from `account`'s tracker and forgets it, unless it
    /// was changed there by hand. Returns whether it is gone. If not, `copy` keeps why.
    func takeBack(_ copy: TimeCopy, from account: TrackerAccount) async throws -> Bool {
        try await bring(copy, to: nil, in: account)
    }

    /// Brings what is there of `copy` to `item`, or removes it for `nil`, as
    /// ``takeBack(_:from:)`` says. One that never got there is forgotten, not sent.
    private func bring(_ copy: TimeCopy, to item: TimeCopyDay.Item?, in account: TrackerAccount) async throws -> Bool {
        // Whether it is there at all must be known first.
        guard try await settle(copy, in: account) else { return false }
        guard copy.worklogID != nil else {
            context.delete(copy)
            return true
        }
        return try await change(copy, to: item, in: account)
    }

    /// Brings the copies of `day` in `places` up to date, and returns whether
    /// it got through: not after a failure that the next day would only have too.
    /// `unknown` gets each lost add, with its day, that could not be looked for.
    private func copy(
        _ day: Date, to places: [TimeCopyPlace], besides unknown: inout [PersistentIdentifier: Date],
        calendar: Calendar, at now: () -> Date,
    ) async throws -> Bool {
        // Read once, and again after each answer, which took a while.
        var read: [TimeCopyDay]?
        for removing in [true, false] {
            var tried: Set<TimeCopyDay.ItemID> = []
            while true {
                guard !isWaitedFor else { throw WorklogSenderError.busy }
                guard !Task.isCancelled else { return false }
                let copied = try read ?? TimeCopyDay.read(
                    DayLog(day: day, in: context, now: now(), calendar: calendar), to: places, in: context,
                )
                read = copied
                if let lost = copied.lazy.flatMap(\.lost).first(where: { unknown[$0.persistentModelID] == nil }) {
                    let id = lost.persistentModelID
                    do {
                        if try await !settle(lost, in: account(lost.trackerAccountID)) {
                            unknown[id] = day
                        }
                    } catch is WorklogFailure {
                        return false
                    }
                    read = nil
                    continue
                }
                guard let next = copied.first(where: { $0.next(removing: removing, after: tried) != nil }),
                      let (item, action) = next.next(removing: removing, after: tried)
                else { break }
                tried.insert(item.id)
                let failure = try await carryOut(action, for: item, in: next)
                try save()
                read = nil
                guard failure?.isOfOneRow != false else { return false }
            }
        }
        return true
    }

    /// Keeps that the time of `places` since `day` may not be there as it is here.
    private func keep(_ places: [TimeCopyPlace], waitingSince day: Date) throws {
        try keep(places) { max($0.since, min(day, $0.waitsSince)) }
    }

    /// Keeps from which day on the time of each of `places` waits, as `first` says.
    private func keep(_ places: [TimeCopyPlace], _ first: (TimeCopyPlace) -> Date) throws {
        var changes = false
        // One may be gone, as when he switched it off while a tracker answered.
        for place in places where place.modelContext != nil {
            let waits = first(place)
            if place.waitsSince != waits {
                place.waitsSince = waits
                changes = true
            }
        }
        if changes {
            try save()
        }
    }

    /// Does `action` for `item` of `day`, and gives why that failed, or `nil`
    /// once it is done, or when what it is about is gone.
    private func carryOut(
        _ action: WorklogAction, for item: TimeCopyDay.Item, in day: TimeCopyDay,
    ) async throws -> WorklogFailure? {
        let copy: TimeCopy
        if let record = item.record {
            copy = record
        } else {
            // Only what goes to a place is ever new there.
            guard let place = day.place else { return nil }
            copy = TimeCopy(day: day.day, topicKey: item.id.topicKey, isAgents: item.id.isAgents, place: place)
            context.insert(copy)
        }
        let isDone = switch action {
        case .remove: try await takeBack(copy, from: day.account)
        case .add: try await add(item, as: copy, to: day.account)
        case .update: try await bring(copy, to: item, in: day.account)
        }
        return isDone || copy.modelContext == nil ? nil : copy.failure
    }

    /// Adds `item`, and keeps in `copy` what that made. One whose answer was
    /// lost goes again as it went, which adds nothing when it is there, and
    /// then as it is now. Returns whether it is there.
    private func add(_ item: TimeCopyDay.Item, as copy: TimeCopy, to account: TrackerAccount) async throws -> Bool {
        guard copy.isOutcomeUnknown else {
            return try await add(item.draft(in: timeZone), on: item.topic, as: copy, to: account)
        }
        guard try await add(copy.draft(in: timeZone), on: TimeTopic(of: copy), as: copy, to: account)
        else { return false }
        guard item.differs(from: copy) else { return true }
        return try await change(copy, to: item, in: account)
    }

    /// Adds `draft`, time on `topic`, and keeps in `copy` what it made.
    /// Before it goes out, it is saved as maybe there. Returns whether it is there.
    private func add(
        _ draft: WorklogDraft, on topic: TimeTopic, as copy: TimeCopy, to account: TrackerAccount,
    ) async throws -> Bool {
        let (scope, accountID, known) = try (copy.scope, account.id, issueKey(of: copy))
        let wasLost = copy.isOutcomeUnknown
        copy.markAdding(seconds: draft.seconds, comment: draft.comment, start: draft.start)
        copy.keepTopic(topic)
        try save()
        switch await answer(while: [copy, account], to: {
            let tracker = try tracker(for: account)
            return try await addApart(draft, in: accountID, keeping: { copy.sentStart = $0 }, by: { draft in
                try await tracker.addWorklog(draft, for: topic, onto: known, in: scope)
            })
        }) {
        case let .success(made):
            copy.issueKey = made.issueKey
            copy.keep(made.worklog, asked: draft.comment)
            return true
        case let .failure(error):
            let failure = WorklogFailure(error)
            copy.fail(failure, of: .add)
            // That this try went nowhere says nothing about the one before. A refusal does: it was the same call.
            copy.isOutcomeUnknown = copy.isOutcomeUnknown || wasLost && failure != .refused
            copy.keepTopic(copy.isOutcomeUnknown ? topic : nil)
            return false
        case nil: return false
        }
    }

    /// Brings the worklog of `copy` to `item`, or removes it for `nil`, once
    /// the tracker shows that nobody else changed it. Returns whether that is done.
    private func change(_ copy: TimeCopy, to item: TimeCopyDay.Item?, in account: TrackerAccount) async throws -> Bool {
        let (id, key) = (copy.worklogID ?? "", copy.issueKey)
        switch await answer(while: [copy, account], to: { try await tracker(for: account).worklog(id, on: key) }) {
        case let .success(found):
            if isDone(item, with: found) {
                if let found {
                    copy.keep(found, asked: found.comment)
                } else {
                    context.delete(copy)
                }
                return true
            }
            guard copy.isOwn(found) else {
                copy.fail(.changedThere)
                return false
            }
            if let found {
                copy.holds(found)
                return try await send(copy, to: item, in: account)
            }
            // Gone by a removal whose answer was lost, and its time is here again.
            copy.worklogID = nil
            (copy.triedSeconds, copy.triedComment) = (nil, nil)
            guard let item else { return true }
            return try await add(item, as: copy, to: account)
        case let .failure(error):
            copy.fail(WorklogFailure(error))
            return false
        case nil: return false
        }
    }

    /// Whether the tracker is as it should be: `found` has the values of
    /// `item`, or there is nothing where nothing should be.
    private func isDone(_ item: TimeCopyDay.Item?, with found: Worklog?) -> Bool {
        found?.seconds == item?.seconds && found?.comment == item?.comment
    }

    /// Sends the change of `copy` to `item`, or its removal for `nil`, and
    /// keeps what came of it. Returns whether it is done.
    private func send(_ copy: TimeCopy, to item: TimeCopyDay.Item?, in account: TrackerAccount) async throws -> Bool {
        let (id, key, comment) = (copy.worklogID ?? "", copy.issueKey, item?.comment ?? "")
        copy.markChanging(seconds: item?.seconds ?? 0, comment: comment)
        try save()
        switch await answer(while: [copy, account], to: { () -> Worklog? in
            let tracker = try tracker(for: account)
            guard let item else {
                try await tracker.removeWorklog(id, from: key)
                return nil
            }
            return try await tracker.updateWorklog(id, on: key, seconds: item.seconds, comment: comment)
        }) {
        case let .success(worklog?):
            copy.keep(worklog, asked: comment)
            return true
        case .success(nil):
            context.delete(copy)
            return true
        case let .failure(error):
            copy.fail(WorklogFailure(error), of: item == nil ? .remove : .update)
            return false
        case nil: return false
        }
    }

    /// The issue that took the project's time on the topic of `copy` last, in
    /// the same scope, or `nil` before the first.
    private func issueKey(of copy: TimeCopy) throws -> String? {
        let (projectID, accountID, scope, key) = (copy.projectID, copy.trackerAccountID, copy.scope, copy.topicKey)
        var descriptor = FetchDescriptor<TimeCopy>(
            predicate: #Predicate {
                $0.projectID == projectID && $0.topicKey == key && $0.trackerAccountID == accountID
                    && $0.scope == scope && $0.issueKey != ""
            },
            sortBy: [SortDescriptor(\.day, order: .reverse)],
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.issueKey
    }
}

private extension TimeCopyDay.Item {
    /// The worklog it goes out as, with its start in `timeZone`.
    func draft(in timeZone: TimeZone) -> WorklogDraft {
        WorklogDraft(seconds: seconds, start: start, timeZone: timeZone, comment: comment, isAgents: id.isAgents)
    }
}

private extension TimeCopy {
    /// Keeps that the tracker holds `worklog`, which went out with the comment `asked`.
    func keep(_ worklog: Worklog, asked: String) {
        adopt(worklog)
        askedComment = worklog.comment == asked ? nil : asked
        keepTopic(nil)
    }

    /// Keeps what an add goes out for, or, with `nil`, that its answer came.
    func keepTopic(_ topic: TimeTopic?) {
        (sentTitle, sentLink) = (topic?.title ?? "", topic?.link)
    }
}
