import Foundation

/// The day as Today's list shows it: the same items as the day's timeline,
/// as rows in time order, what a key or a click does with each, and what an
/// empty day says.
///
/// Today and a later day hold the timeline's meetings, entries and running
/// block, see ``DayTimeline/items``, its time off for part of the day, see
/// ``DayTimeline/offHours``, the plan's blocks and breaks, missed and taken
/// ones too, and the free time a new item can take, see
/// ``PlanningDay/openings``. A past day holds the timeline's items, its time
/// off and the blocks of its plan, see ``PastPlan/blocks``, read only, and no
/// free time, as its timeline draws no gaps. With no calendar the timeline
/// has no meetings and no time off, so neither has the list.
///
/// A snapshot, like ``DayTimeline``: read it again after a change.
public struct DayList {
    /// What a row is.
    public enum Kind {
        /// A meeting, an entry or the running block, as the timeline has it.
        case item(DayTimeline.Item)
        /// A planned block or break of today or a later day, missed and taken ones too.
        case planned(PlannedItem)
        /// A block of a past day's plan, at its planned time, read only.
        case pastPlanned(PastPlan.Block)
        /// A workspace's time off for part of the day.
        case offHours(DayTimeline.OffHours)
        /// Free time that takes a new block or break.
        case free(PlanningDay.Opening)
    }

    /// One row of the list.
    public struct Row: Identifiable {
        /// What it is.
        public let kind: Kind
        /// Where it starts on the day.
        public let start: Date
        /// Where it ends on the day.
        public let end: Date

        /// Unique on the day, and the same from one reading to the next.
        public var id: String {
            switch kind {
            case let .item(item): item.id
            case let .planned(.block(block)): "planned \(block.id)"
            case let .planned(.plannedBreak(plannedBreak)): "planned break \(plannedBreak.id)"
            case let .pastPlanned(block): "planned \(block.id)"
            case let .offHours(off): off.id
            case let .free(opening): "free \(opening.id.timeIntervalSinceReferenceDate)"
            }
        }

        /// Whether it is free time.
        var isFree: Bool {
            if case .free = kind {
                return true
            }
            return false
        }

        /// The place among rows of the same start and end, in the order the
        /// timeline lists its parts: meetings, entries, the running block,
        /// time off, planned blocks, planned breaks, then free time.
        var rank: Int {
            switch kind {
            case let .item(item):
                switch item.kind {
                case .meeting: 0
                case .entry: 1
                case .runningBlock: 2
                }
            case .offHours: 3
            case .planned(.block), .pastPlanned: 4
            case .planned(.plannedBreak): 5
            case .free: 6
            }
        }
    }

    /// What an empty day says in one line.
    public enum Empty: Equatable, Sendable {
        /// Today or a later day: "Nothing planned for Thursday. Draw on the timeline."
        case nothingPlanned
        /// A past day: "Nothing tracked on Monday."
        case nothingTracked
    }

    /// What a key, a click or VoiceOver asks of a row.
    public enum Intent: Sendable {
        /// Return, Space, a click, or VoiceOver's default action and "Add block…".
        case open
        /// VoiceOver's "Add break…" on free time.
        case addBreak
        /// Delete or Fn-Delete.
        case remove
    }

    /// What the list does for an ``Intent``.
    public enum Action {
        /// The entry's form opens.
        case edit(TimeEntry)
        /// The entry is deleted once he says so.
        case delete(TimeEntry)
        /// The planned item's form opens, as a click on the timeline does.
        case open(PlannedItem)
        /// The planned item is removed, as Delete on the timeline does.
        case remove(PlannedItem)
        /// The form of a new item opens, as Return on chosen free time does
        /// on the timeline. Once it is added, its row is chosen, see ``rowID(of:)``.
        case add(NewPlanItem)
    }

    /// The day, from its midnight to the next.
    public let bounds: DateInterval
    /// The rows, by start, then by end, then in the order of ``Row/rank``,
    /// so rows that tie keep one order from one reading to the next.
    public let rows: [Row]
    /// Whether the day can be planned: today or a later day, not a past day.
    public let canPlan: Bool

    /// The list of today or a later day: the items and time off of
    /// `timeline`, and the blocks, breaks and free time of `planning`, the
    /// same day's plan, as Today's timeline draws them.
    public init(_ timeline: DayTimeline, planning: PlanningDay) {
        let planned = planning.plan.blocks.map(PlannedItem.block) + planning.plan.breaks.map(PlannedItem.plannedBreak)
        self.init(
            timeline,
            plan: planned.map { (Kind.planned($0), $0.plannedInterval) }
                + planning.openings.map { (Kind.free($0), $0.interval) },
            canPlan: true,
        )
    }

    /// The list of a past day: the items and time off of `timeline`, and
    /// the blocks of `past`, the same day's plan, as its read-only timeline
    /// draws them.
    public init(_ timeline: DayTimeline, past: PastPlan) {
        self.init(timeline, plan: past.blocks.map { (Kind.pastPlanned($0), $0.interval) }, canPlan: false)
    }

    /// The rows of `timeline` and of `plan`, each part of the plan at its
    /// time clipped to the day, as the timeline draws it.
    private init(_ timeline: DayTimeline, plan: [(Kind, DateInterval)], canPlan: Bool) {
        let day = timeline.bounds
        let items = timeline.items.map { Row(kind: .item($0), start: $0.start, end: $0.end) }
        let off = timeline.offHours.map { Row(kind: .offHours($0), start: $0.start, end: $0.end) }
        let planned = plan.map { kind, interval in
            let start = min(max(interval.start, day.start), day.end)
            return Row(kind: kind, start: start, end: max(start, min(interval.end, day.end)))
        }
        rows = (items + off + planned).enumerated()
            .sorted { ($0.element.start, $0.element.end, $0.element.rank, $0.offset)
                < ($1.element.start, $1.element.end, $1.element.rank, $1.offset)
            }
            .map(\.element)
        bounds = day
        self.canPlan = canPlan
    }

    /// What the day says in one line when it has no row but free time, or
    /// `nil` while it has one: today and a later day that nothing is
    /// planned, a past day that nothing was tracked. A past day with
    /// meetings shows them instead.
    public var empty: Empty? {
        guard rows.allSatisfy(\.isFree) else { return nil }
        return canPlan ? .nothingPlanned : .nothingTracked
    }

    /// What `intent` does with the row `id`, or `nil` when it does nothing:
    /// with no row chosen, on a meeting, the running block, time off or a
    /// past day's plan, as on their timeline, and Delete on an entry of the
    /// running block, which takes only a note, see ``EntryEditor/isNoteOnly(_:)``.
    public func action(_ intent: Intent, on id: Row.ID?) -> Action? {
        guard let row = rows.first(where: { $0.id == id }) else { return nil }
        switch (row.kind, intent) {
        case let (.item(item), .open):
            guard case let .entry(entry) = item.kind else { return nil }
            return .edit(entry.entry)
        case let (.item(item), .remove):
            guard case let .entry(entry) = item.kind, !EntryEditor.isNoteOnly(entry.entry) else { return nil }
            return .delete(entry.entry)
        case let (.planned(item), .open):
            return .open(item)
        case let (.planned(item), .remove):
            return .remove(item)
        case let (.free(opening), .open), let (.free(opening), .addBreak):
            return .add(NewPlanItem(
                start: opening.earliestStart, minutes: nil, end: opening.interval.end, isBreak: intent == .addBreak,
            ))
        case (.item, .addBreak), (.planned, .addBreak), (.free, .remove), (.pastPlanned, _), (.offHours, _):
            return nil
        }
    }

    /// The meeting `row` offers to add as meeting entries: a meeting that is
    /// over and not tracked, see ``DayTimeline/Item/isNotTracked``, on a day
    /// that can be planned. A past day offers none, as its timeline does not.
    public func meetingToAdd(on row: Row) -> CalendarEvent? {
        guard canPlan, case let .item(item) = row.kind, item.isNotTracked, case let .meeting(meeting) = item.kind
        else { return nil }
        return meeting
    }

    /// The row chosen once `action`, taken on the row `id`, starts: none
    /// after a planned item's removal, as on the timeline, otherwise that
    /// row, which an entry's deletion leaves once he says so.
    public static func chosen(after action: Action, on id: Row.ID?) -> Row.ID? {
        if case .remove = action {
            return nil
        }
        return id
    }

    /// The identifier of the row of `item`, which is chosen once a form added it.
    public static func rowID(of item: PlannedItem) -> Row.ID {
        Row(kind: .planned(item), start: item.plannedStart, end: item.plannedInterval.end).id
    }
}
