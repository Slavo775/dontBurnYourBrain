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
        /// ⇧Delete: "Not going to any" on a repeating meeting, otherwise as Delete.
        case removeSeries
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
        /// The meeting's step, as Return and Delete take it on the timeline,
        /// see ``PlanChoice``: added or counted in the offer's workspace, or
        /// in one asked for when it has none, or removed from tracked time
        /// after one confirmation. The row stays chosen.
        case meeting(MeetingStep, MeetingOffer)
    }

    /// The day, from its midnight to the next.
    public let bounds: DateInterval
    /// The rows in the timeline's order, the one VoiceOver reads it in: by
    /// start, and rows that start together in the order it draws them. Its
    /// items come first, by end as ``DayTimeline/items`` has them, then its
    /// time off, then the plan: blocks, breaks and free time, or a past
    /// day's blocks, each in its plan's order. Whatever their ends.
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
        // The order `TodayTimeline.places(ofUnsorted:)` gives: by start, then where it is drawn.
        rows = (items + off + planned).enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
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
    /// with no row chosen, on the running block, time off or a past day's
    /// plan, as on their timeline, and Delete on an entry of the running
    /// block, which takes only a note, see ``EntryEditor/isNoteOnly(_:)``. On
    /// a meeting, on any day, Return takes its offer's
    /// ``MeetingOffer/stepOnReturn`` and Delete its ``MeetingOffer/stepOnDelete``,
    /// as on the timeline, and nothing else does anything here: what marks a
    /// meeting is ``attendance(_:on:)``'s. Elsewhere ⇧Delete does what Delete does.
    public func action(_ intent: Intent, on id: Row.ID?) -> Action? {
        guard let row = rows.first(where: { $0.id == id }) else { return nil }
        if case let .item(item) = row.kind, case .meeting = item.kind {
            return item.offer.flatMap { Self.action(intent, on: $0) }
        }
        let intent = intent == .removeSeries ? .remove : intent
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
        case (.item, .addBreak), (.planned, .addBreak), (.free, .remove), (.pastPlanned, _), (.offHours, _),
             (_, .removeSeries):
            return nil
        }
    }

    /// The entry that L asks to log on the row `id`: an entry's, or `nil`
    /// on any other row and with no row chosen. Whether its time can be
    /// logged is the day's review's to say, see ``TimeReview/entryLog(for:)``,
    /// so L on an entry that review offers nothing for does nothing.
    public func entryToLog(on id: Row.ID?) -> TimeEntry? {
        guard let row = rows.first(where: { $0.id == id }), case let .item(item) = row.kind,
              case let .entry(entry) = item.kind
        else { return nil }
        return entry.entry
    }

    /// What `intent` takes on a meeting that offers `offer`, as on the timeline.
    private static func action(_ intent: Intent, on offer: MeetingOffer) -> Action? {
        switch intent {
        case .open: offer.stepOnReturn.map { .meeting($0, offer) }
        case .remove: offer.stepOnDelete.map { .meeting($0, offer) }
        case .removeSeries, .addBreak: nil
        }
    }

    /// What `intent` marks on the meeting of the row `id`, as the same key
    /// marks it on the timeline, see ``PlanChoice``, at once, or `nil`: on
    /// any day, Delete marks a meeting "Not going" when it takes nothing
    /// back, see ``MeetingOffer/attendanceOnDelete``, ⇧Delete marks a
    /// repeating one "Not going to any", and Return takes back a meeting he
    /// is not going to, "Going after all". The row stays chosen. Take it
    /// before ``action(_:on:)``, which does nothing then.
    public func attendance(_ intent: Intent, on id: Row.ID?) -> (Attendance, CalendarEvent)? {
        guard let row = rows.first(where: { $0.id == id }), case let .item(item) = row.kind,
              case let .meeting(meeting) = item.kind
        else { return nil }
        let attendance: Attendance? = switch intent {
        case .open: item.isSkipped ? .goingAfterAll : nil
        case .remove: item.offer?.attendanceOnDelete
        case .removeSeries: item.offer?.attendanceOnShiftDelete
        case .addBreak: nil
        }
        return attendance.map { ($0, meeting) }
    }

    /// What the meeting `row` offers, its button, menu and keys, as on its
    /// timeline, see ``DayTimeline/Item/offer``: on any day, a past one too,
    /// "Add as meeting", "Count for Acme" or "Remove from tracked time".
    /// `nil` for another row and for a meeting that offers nothing, such as
    /// one under way or not counted, and with no calendar there is none.
    public func meetingOffer(on row: Row) -> MeetingOffer? {
        guard case let .item(item) = row.kind, case .meeting = item.kind, item.offer?.step != nil else { return nil }
        return item.offer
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
