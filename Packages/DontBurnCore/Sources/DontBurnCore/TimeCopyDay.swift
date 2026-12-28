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
        let seconds: Int
        /// The notes of its entries, as the tracker keeps them.
        let comment: String
        let start: Date
        /// What was written of it, or `nil` before the first try.
        let record: TimeCopy?
    }

    let day: Date
    let place: TimeCopyPlace
    let account: TrackerAccount
    /// Whether time still goes there. Once the project's own tracker is that
    /// one, time is only taken back, all of it or the part that got an issue
    /// of that tracker, whose time goes there as the issue's.
    let isOpen: Bool
    let items: [Item]

    /// The time in `log` for each of `places`, but those whose day he
    /// switched it on is later, whose project's time is not tracked, or
    /// whose project or account is gone. An account that was connected again
    /// has its places from before only once it is the project's own tracker,
    /// so time is taken back there and none is added.
    static func read(_ log: DayLog, to places: [TimeCopyPlace], in context: ModelContext) throws -> [Self] {
        let day = log.day
        let projects = try context.fetch(FetchDescriptor<Project>())
        let accounts = try context.fetch(FetchDescriptor<TrackerAccount>())
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate { $0.day == day }))
        let records = try context.fetch(FetchDescriptor<TimeCopy>(predicate: #Predicate { $0.day == day }))
        return try places.compactMap { place in
            // Gone while a tracker answered.
            guard place.modelContext != nil, day >= place.since,
                  let project = projects.first(where: { $0.id == place.projectID }), project.isTimeTracked,
                  let account = accounts.first(where: { account in
                      place.trackerAccountID == account.id
                          || project.trackerAccount?.id == account.id && TimeCopyRoster.tookCopies(place, in: account)
                  })
            else { return nil }
            var parts = try Parts(of: project, in: context, besides: account.id)
            parts.add(log)
            try parts.add(accepted)
            let mine = records.filter { $0.projectID == project.id && $0.trackerAccountID == account.id }
            try parts.add(mine)
            return Self(
                day: day, place: place, account: account, isOpen: project.trackerAccount?.id != account.id,
                items: parts.items(over: mine, for: account.kind),
            )
        }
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

    /// What is left to do for `item`, or `nil` for nothing. A record that
    /// holds nothing, and is only why a try failed, is removed with its time.
    /// What went to another place is taken back there before it goes here.
    /// One whose last try failed is looked at again even when nothing
    /// differs any longer, so it does not say so for ever.
    func action(for item: Item) -> WorklogAction? {
        let isGone = item.seconds < 60
        guard let record = item.record else { return isGone || !isOpen ? nil : .add }
        if isGone || isOpen && record.scope != place.scope {
            return .remove
        }
        guard isOpen else { return item.seconds < record.mostSeconds ? .update : nil }
        if record.worklogID == nil {
            return .add
        }
        return item.differs(from: record) || record.failure != nil ? .update : nil
    }
}

extension TimeCopy {
    /// The most seconds the tracker may hold of it: what the app knows of,
    /// or what an add or a change sent whose answer was lost.
    var mostSeconds: Int {
        mayHoldWorklog ? max(sentSeconds, triedSeconds ?? 0) : 0
    }
}

extension TimeCopyDay.Item {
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
    private let accountID: UUID
    private var parts: [TimeCopyDay.ItemID: Part] = [:]

    /// None yet of the time of `project` besides that on issues of the account `accountID`.
    init(of project: Project, in context: ModelContext, besides accountID: UUID) throws {
        self.project = project
        self.context = context
        self.accountID = accountID
    }

    /// Adds the project's entries in `log` that count and ended.
    mutating func add(_ log: DayLog) {
        for item in log.items where item.counts && !item.isRunning && item.entry.project?.id == project.id {
            guard let topic = TimeTopic(of: item.entry, besides: accountID) else { continue }
            var part = parts[id(of: topic, isAgents: false)] ?? Part(topic: topic, start: item.start)
            part.seconds += Int(item.length)
            part.entries.append(item.entry)
            // The latest title, as History's, over a key alone.
            if topic.title != topic.key || part.topic.title == part.topic.key {
                part.topic = topic
            }
            parts[id(of: topic, isAgents: false)] = part
        }
    }

    /// Adds the agents' time he `accepted` for the project.
    mutating func add(_ accepted: [AcceptedProposal]) throws {
        for accepted in accepted where accepted.projectID == project.id && accepted.trackerAccountID != accountID {
            let topic = try TimeTopic(key: accepted.issueKey, in: project, context)
            parts[id(of: topic, isAgents: true), default: Part(topic: topic, start: accepted.start)]
                .seconds += max(0, accepted.minutes) * 60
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
