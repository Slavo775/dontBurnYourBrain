import Foundation
import SwiftData

/// One project's time of one day as it is written to a second tracker: a
/// stretch for each thing it was for, and the agents' apart.
///
/// The minutes are the day view's, never rounded, and what he changed in
/// Time review for the project's own tracker does not count here, since that
/// is what goes to others. Entries that name no issue are the meetings', or the rest's.
struct TimeCopyDay {
    /// What tells the stretches of a day apart.
    struct ItemID: Hashable {
        let projectID: UUID
        let topicKey: String
        let isAgents: Bool
    }

    /// The day's time on one thing, and what was written of it.
    struct Item {
        let id: ItemID
        let topic: TimeTopic
        /// Its time in whole minutes, as seconds, 0 once it is gone. An entry counts once it ended.
        fileprivate(set) var seconds: Int
        /// The notes of its entries, as the tracker keeps them.
        let comment: String
        let start: Date
        /// What was written of it, or `nil` before the first try.
        let record: TimeCopy?
    }

    let day: Date
    /// Where time still goes, or `nil` once the project's own tracker is the
    /// account's. Time is then only taken back, all of it or the part that got
    /// an issue of that tracker, whose time goes there as the issue's. What
    /// only went to another thing of the day stays, see ``evened(_:)``.
    let place: TimeCopyPlace?
    let account: TrackerAccount
    let items: [Item]
    /// The adds to the account whose answer was lost and that stand for time
    /// here. Until it is known whether they are there, that time is not copied.
    let lost: [WorklogPush]

    /// The time in `log` for each of `places`, but those whose day he
    /// switched it on is later, whose project's time is not tracked, or
    /// whose project or account is gone.
    ///
    /// Once the account is the project's own tracker, what was copied says by
    /// itself what is there: it is read wherever and whenever it was copied,
    /// whatever place is left, and time is only taken back.
    static func read(_ log: DayLog, to places: [TimeCopyPlace], in context: ModelContext) throws -> [Self] {
        let day = log.day
        let projects = try context.fetch(FetchDescriptor<Project>()).filter(\.isTimeTracked)
        let accounts = try context.fetch(FetchDescriptor<TrackerAccount>())
        let records = try context.fetch(FetchDescriptor<TimeCopy>(predicate: #Predicate { $0.day == day }))
        let copied = try places.compactMap { place -> Self? in
            // Gone while a tracker answered.
            guard place.modelContext != nil, day >= place.since,
                  let project = projects.first(where: { $0.id == place.projectID }),
                  let account = accounts.first(where: { $0.id == place.trackerAccountID }),
                  project.trackerAccount?.id != account.id
            else { return nil }
            return try Self(log, of: project, in: account, at: place, context)
        }
        let own = try projects.compactMap { project -> Self? in
            guard let account = project.trackerAccount,
                  records.contains(where: { $0.projectID == project.id && $0.trackerAccountID == account.id })
            else { return nil }
            return try Self(log, of: project, in: account, at: nil, context)
        }
        return own + copied
    }

    /// The time of `project` in `log` that is not on issues of `account`, to
    /// go to `place` there, or to be taken back at most with `nil`. Agents'
    /// time counts when it began before `until`, and with a `place` also on
    /// issues of `account`, since no row of the project sends it there any more.
    init(
        _ log: DayLog, of project: Project, in account: TrackerAccount, at place: TimeCopyPlace?,
        until: Date = .distantFuture, _ context: ModelContext,
    ) throws {
        let (day, projectID, accountID) = (log.day, project.id, account.id)
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(
            predicate: #Predicate { $0.day == day && $0.start < until },
        ))
        let mine = try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate { $0.day == day && $0.projectID == projectID && $0.trackerAccountID == accountID },
        ))
        let sent = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.trackerAccountID == accountID
        }))
        var parts = Parts(of: project, in: context, besides: account)
        parts.add(log)
        try parts.add(accepted, isCopied: place != nil)
        let held = parts.leaveOut(sent)
        try parts.add(mine)
        self.day = day
        self.place = place
        self.account = account
        // Without a place, the project's own row looks for them.
        lost = place == nil ? [] : held.filter(\.isOutcomeUnknown)
        let items = parts.items(over: mine, for: account.kind)
        self.items = place == nil ? Self.evened(items) : items
    }

    /// `items` of a day of which nothing more is copied, with the time that is
    /// here beyond what was written of one thing counted to another that has
    /// less here than was written, his and the agents' apart. Such time, as of
    /// an entry that got another ticket since, is there nowhere else, so what
    /// was written is taken back only as far as the day has less time.
    private static func evened(_ items: [Item]) -> [Item] {
        var items = items
        for short in items.indices {
            for long in items.indices where items[long].id.isAgents == items[short].id.isAgents {
                let moved = min(-items[short].beyondRecord, items[long].beyondRecord)
                guard moved > 0 else { continue }
                items[short].seconds += moved
                items[long].seconds -= moved
            }
        }
        return items
    }

    /// The first item that is to be taken back, when `removing`, or else to be
    /// written, and was not `tried`, with what is to do for it.
    func next(removing: Bool, after tried: Set<ItemID>) -> (item: Item, action: WorklogAction)? {
        for item in items where !tried.contains(item.id) {
            if let action = action(for: item), (action == .remove) == removing {
                return (item, action)
            }
        }
        return nil
    }

    /// Whether something is left to do.
    var isLeft: Bool {
        items.contains { action(for: $0) != nil }
    }

    /// What is left to do for `item`, or `nil` for nothing. A record that
    /// holds nothing, and is only why a try failed, is removed with its time.
    /// What went to another place is taken back there before it goes here.
    /// One whose last try failed is looked at again even when nothing
    /// differs any longer, so it does not say so for ever.
    func action(for item: Item) -> WorklogAction? {
        let isGone = item.seconds < 60
        guard let record = item.record else { return isGone || place == nil ? nil : .add }
        if isGone || place.map({ $0.scope != record.scope }) == true {
            return .remove
        }
        guard place != nil else { return item.seconds < record.mostSeconds ? .update : nil }
        if record.worklogID == nil {
            return .add
        }
        return item.differs(from: record) || record.failure != nil ? .update : nil
    }
}

extension SentWorklog {
    /// The most seconds the tracker may hold of it: what the app knows of,
    /// or what an add or a change sent whose answer was lost.
    var mostSeconds: Int {
        mayHoldWorklog ? max(sentSeconds, triedSeconds ?? 0) : 0
    }
}

extension TimeCopyDay.Item {
    /// The seconds here that the tracker holds none of, or, below 0, how many it may hold beyond those here.
    var beyondRecord: Int {
        seconds - (record?.mostSeconds ?? 0)
    }

    /// Whether its time or comment differs from what `record` holds, or may,
    /// as after a change whose answer was lost.
    func differs(from record: TimeCopy) -> Bool {
        record.triedSeconds != nil || seconds != record.sentSeconds
            || comment != record.askedComment ?? record.sentComment
    }
}

/// A project's time of one day, added up for each thing it was for.
private struct Parts {
    private struct Part {
        var topic: TimeTopic
        var start: Date
        var seconds = 0
        var entries: [TimeEntry] = []
    }

    private let project: Project
    private let context: ModelContext
    private let account: TrackerAccount
    private var parts: [TimeCopyDay.ItemID: Part] = [:]
    /// The seconds here that an issue of the account may hold already: his
    /// whose link lost its account when that was removed, and the agents' he
    /// accepted onto one.
    private var onIssues: [TimeCopyDay.ItemID: Int] = [:]

    /// None yet of the time of `project` besides that on issues of `account`.
    init(of project: Project, in context: ModelContext, besides account: TrackerAccount) {
        self.project = project
        self.context = context
        self.account = account
    }

    /// Adds the project's entries in `log` that count and ended.
    mutating func add(_ log: DayLog) {
        for item in log.items where item.counts && !item.isRunning && item.entry.project?.id == project.id {
            guard let topic = TimeTopic(of: item.entry, besides: account.id) else { continue }
            var part = parts[id(of: topic, isAgents: false)] ?? Part(topic: topic, start: item.start)
            part.seconds += Int(item.length)
            part.entries.append(item.entry)
            // The latest title, as History's, over a key alone.
            if topic.title != topic.key || part.topic.title == part.topic.key {
                part.topic = topic
            }
            parts[id(of: topic, isAgents: false)] = part
            if let link = item.entry.issueLink, link.trackerAccount == nil, link.trackerKind == account.kind {
                onIssues[id(of: topic, isAgents: false), default: 0] += Int(item.length)
            }
        }
    }

    /// Takes off the time on issues of the account what it holds of it by
    /// `sent`, as the issue's own time, and gives those of `sent` that hold some.
    mutating func leaveOut(_ sent: [WorklogPush]) -> [WorklogPush] {
        sent.filter { push in
            let id = TimeCopyDay.ItemID(projectID: project.id, topicKey: push.issueKey, isAgents: push.isAgents)
            let held = min(onIssues[id] ?? 0, push.mostSeconds + push.elsewhereSeconds)
            parts[id]?.seconds -= held
            return held > 0
        }
    }

    /// Adds the agents' time he `accepted` for the project, and that on issues of the account only when it `isCopied`.
    mutating func add(_ accepted: [AcceptedProposal], isCopied: Bool) throws {
        for accepted in accepted where accepted.projectID == project.id {
            let isOnIssue = accepted.trackerAccountID == account.id
            guard isCopied || !isOnIssue else { continue }
            let topic = try TimeTopic(key: accepted.issueKey, in: project, context)
            let (id, seconds) = (id(of: topic, isAgents: true), max(0, accepted.minutes) * 60)
            parts[id, default: Part(topic: topic, start: accepted.start)].seconds += seconds
            if isOnIssue {
                onIssues[id, default: 0] += seconds
            }
        }
    }

    /// Adds, with no time, what `records` say was written of something whose time is gone.
    mutating func add(_ records: [TimeCopy]) throws {
        for record in records {
            let id = TimeCopyDay.ItemID(
                projectID: project.id, topicKey: record.topicKey, isAgents: record.isAgents,
            )
            if parts[id] == nil {
                let topic = try TimeTopic(key: record.topicKey, in: project, context)
                parts[id] = Part(topic: topic, start: record.sentStart)
            }
        }
    }

    /// Each with its record of `records`, for a tracker of `kind`, in the order they started.
    func items(over records: [TimeCopy], for kind: TrackerKind) -> [TimeCopyDay.Item] {
        parts.map { id, part in
            TimeCopyDay.Item(
                id: id, topic: part.topic, seconds: min(part.seconds, Int(TimeReview.maximumTime)),
                comment: kind.worklogComment(TimeReview.prefill(from: part.entries, push: nil)), start: part.start,
                // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
                record: records.first { $0.topicKey == id.topicKey && $0.isAgents == id.isAgents },
            )
        }
        .sorted { ($0.start, $0.id.name) < ($1.start, $1.id.name) }
    }

    private func id(of topic: TimeTopic, isAgents: Bool) -> TimeCopyDay.ItemID {
        TimeCopyDay.ItemID(projectID: project.id, topicKey: topic.key, isAgents: isAgents)
    }
}

private extension TimeCopyDay.ItemID {
    /// What orders it among others that started at the same time.
    var name: String {
        isAgents ? "\(topicKey) agents" : topicKey
    }
}
