import Foundation
import SwiftData

/// One day as a timeline: its meetings, its entries and the running block,
/// in time order, as the window's Today and the expanded panel's Today list
/// show them.
///
/// A snapshot, like ``DayLog``: read it again after a change. The running
/// block shows whole, from its start to its planned end, in place of its own
/// entries. Each item's times are clipped to the day, and a meeting and the
/// running block keep their whole times in their ``Kind``. With no meetings,
/// such as when no calendar counts, it holds the entries and the running
/// block alone. A meeting he is not going to, see ``MeetingDay/skipped``,
/// is an item too, marked ``Item/isSkipped``, so it can be drawn faded and
/// taken back. It offers nothing else, and the panel leaves it out.
public struct DayTimeline {
    /// What an item is.
    public enum Kind {
        /// A meeting that counts, with its whole times.
        case meeting(CalendarEvent)
        /// An entry's part of the day, not one of the running block's.
        case entry(DayLog.Item)
        /// The running block, with the timer's report at the timeline's
        /// moment: whether it works, is paused or on a break, its whole
        /// planned end, past midnight too, and the time its countdown shows.
        case runningBlock(TimeBlock, TimerStatus)
    }

    /// One item on the timeline.
    public struct Item: Identifiable {
        /// What it is.
        public let kind: Kind
        /// Where it starts on the day.
        public let start: Date
        /// Where it ends on the day: an entry's end, `now` for a running
        /// entry, the running block's planned end, or a meeting's end, but
        /// never past the day's end.
        public let end: Date
        /// The entry's or the block's workspace, or the one the meeting's
        /// calendar belongs to, or `nil` for none.
        public let workspace: Workspace?
        /// Unique on the day: a meeting's occurrence, an entry or the block.
        public let id: String
        /// Whether it is a meeting that counts, see ``TimeOffDay/counts(_:)``,
        /// is over and can become meeting entries, see
        /// ``TimerEngine/offers(_:at:)``: Today marks it "not tracked".
        /// Always `false` for an entry and the running block.
        public let isNotTracked: Bool
        /// Whether it counts: `false` for a meeting of a workspace that is
        /// off at the time, see ``TimeOffDay/counts(_:)``, which Today marks
        /// "not counted". Always `true` for an entry and the running block.
        public var isCounted = true
        /// What a meeting that counts offers at the timeline's moment, see
        /// ``MeetingOffers``. `nil` for a meeting that is not counted or
        /// skipped, an entry and the running block.
        public var offer: MeetingOffer?
        /// Whether it is a meeting he is not going to, see
        /// ``MeetingDay/skipped``: its time is free, and it offers "Going
        /// after all" alone. Always `false` for an entry and the running block.
        public var isSkipped = false

        /// The marks its menu, its VoiceOver actions and its keys offer:
        /// "Going after all" on a skipped meeting, otherwise its offer's,
        /// see ``MeetingOffer/attendances``. None for an entry, the running
        /// block and a meeting that is not counted.
        public var attendances: [Attendance] {
            isSkipped ? [.goingAfterAll] : offer?.attendances ?? []
        }

        /// The meeting's or the running block's whole length, past the day's
        /// ends too, or an entry's length on the day.
        public var length: TimeInterval {
            switch kind {
            case let .meeting(meeting): meeting.end.timeIntervalSince(meeting.start)
            case let .runningBlock(block, status): (status.plannedEnd ?? end).timeIntervalSince(block.plannedStart)
            case .entry: end.timeIntervalSince(start)
            }
        }
    }

    /// A workspace's time off inside the day that does not take its whole
    /// working day, as Today hatches it. Never a meeting, never time worked,
    /// never added as a meeting, and in no total. Time off he worked anyway
    /// is left out, as it is off no longer, and time off all day has its band alone.
    public struct OffHours: Identifiable {
        /// The workspace, or `nil` for every workspace.
        public let workspace: Workspace?
        /// Where it starts on the day.
        public let start: Date
        /// Where it ends on the day.
        public let end: Date

        /// Unique on the day.
        public var id: String {
            "off \(workspace?.id.uuidString ?? "every") \(start.timeIntervalSinceReferenceDate)"
        }
    }

    /// The day, from its midnight to the next.
    public let bounds: DateInterval
    /// The items, by start, then by end.
    public let items: [Item]
    /// The day's time off of part of a day, by workspace in the order of its
    /// first mark, then by start. Empty without the day's meetings.
    public let offHours: [OffHours]

    /// The timeline of the day that holds `day` in `calendar`, with `entries`
    /// of that day, the meetings of `meetings` when it is that day, each in
    /// the workspace `choices` give its calendar, and the running block read
    /// from `context` at `now`. Call it after ``TimerEngine/settle(at:)``.
    /// Time off that covers its workspace's hours, its own or `workingHours`,
    /// the day's hours, for one without, has its band alone, see ``offHours``.
    ///
    /// Pass no entries for meetings and the running block alone.
    public init(
        day: Date,
        entries: [DayLog.Item],
        meetings: MeetingDay?,
        choices: CalendarChoices,
        in context: ModelContext,
        now: Date,
        calendar: Calendar,
        workingHours: WorkingHours = .standard,
    ) throws {
        let bounds = MeetingDay.bounds(ofDayContaining: day, in: calendar)
        let engine = TimerEngine(context: context)
        let running = try engine.runningBlock()
        let workspaces = try Dictionary(
            context.fetch(FetchDescriptor<Workspace>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first },
        )
        var items: [Item] = []
        // A day's meetings read before midnight are not the next day's.
        let thisDay = meetings?.bounds == bounds ? meetings : nil
        // A meeting he worked anyway during counts.
        let timeOff = try thisDay.map { try TimeOffDay($0, in: context).withoutWorkedAnyway }
        let offers = try timeOff.map { try MeetingOffers($0, in: context, now: now) }
        let workspace = { (meeting: CalendarEvent) in choices.workspaceID(of: meeting).flatMap { workspaces[$0] } }
        items += (thisDay?.meetings ?? []).map { meeting in
            Item(
                meeting, in: bounds, workspace: workspace(meeting), offer: offers?.offer(for: meeting),
                isCounted: timeOff?.counts(meeting) ?? true,
            )
        }
        items += (thisDay?.skipped ?? []).map { Item($0, in: bounds, workspace: workspace($0), isSkipped: true) }
        let runningID = running?.persistentModelID
        for entry in entries where runningID == nil || entry.entry.block?.persistentModelID != runningID {
            items.append(Item(entry))
        }
        if let running {
            let status = engine.status(of: running, at: now)
            let start = max(running.plannedStart, bounds.start)
            let end = min(max(running.plannedStart, status.plannedEnd ?? now), bounds.end)
            if start < end {
                items.append(Item(
                    kind: .runningBlock(running, status), start: start, end: end, workspace: running.workspace,
                    id: "block \(running.id)", isNotTracked: false,
                ))
            }
        }
        self.bounds = bounds
        self.items = items.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        offHours = timeOff.map { timeOff in
            timeOff.markedWorkspaceIDs.filter { !timeOff.isOffAllDay($0, during: workingHours) }.flatMap { id in
                timeOff.offTimes(of: id).map {
                    OffHours(workspace: id.flatMap { workspaces[$0] }, start: $0.start, end: $0.end)
                }
            }
        } ?? []
    }

    /// The meetings and the running block that are not over at `moment`, in
    /// time order: the expanded panel's short list of what is still ahead.
    /// Entries are left out, since they are past, and so are the meetings
    /// he is not going to, which keeps the list short.
    public func ahead(of moment: Date) -> [Item] {
        items.filter { item in
            if case .entry = item.kind {
                return false
            }
            return item.end > moment && !item.isSkipped
        }
    }
}

extension DayTimeline.Item {
    /// The item of `meeting`, clipped to the day `bounds`, in `workspace`:
    /// one that counts as `isCounted` says and offers `offer`, or with
    /// `isSkipped` one he is not going to.
    init(
        _ meeting: CalendarEvent, in bounds: DateInterval, workspace: Workspace?, offer: MeetingOffer? = nil,
        isCounted: Bool = true, isSkipped: Bool = false,
    ) {
        self.init(
            kind: .meeting(meeting), start: max(meeting.start, bounds.start), end: min(meeting.end, bounds.end),
            workspace: workspace, id: "meeting \(meeting.id) \(meeting.start.timeIntervalSinceReferenceDate)",
            isNotTracked: offer?.step == .add, isCounted: isCounted, offer: offer, isSkipped: isSkipped,
        )
    }

    /// The item of `entry`, its part of the day, as the timeline and a day's
    /// list of its entries alone both have it.
    init(_ entry: DayLog.Item) {
        self.init(
            kind: .entry(entry), start: entry.start, end: entry.end, workspace: entry.entry.workspace,
            id: "entry \(entry.entry.id)", isNotTracked: false,
        )
    }
}

public extension DayTimeline {
    /// One row of the expanded panel's "Today": an item of the timeline, or
    /// a planned block or break, which a click starts.
    enum Row: Identifiable {
        /// A meeting or the running block, as ``DayTimeline/ahead(of:)`` gives it.
        case item(Item)
        /// A planned block of the day, due or still ahead.
        case planned(TimeBlock)
        /// A planned break of the day, never started, due or still ahead.
        case plannedBreak(TimeBlock)

        /// Where it starts: the item's start, or the planned start.
        public var start: Date {
            switch self {
            case let .item(item): item.start
            case let .planned(block): block.plannedStart
            case let .plannedBreak(plannedBreak): plannedBreak.plannedStart
            }
        }

        /// Where it ends: the item's end, or the planned end.
        public var end: Date {
            switch self {
            case let .item(item): item.end
            case let .planned(block): block.plannedInterval.end
            case let .plannedBreak(plannedBreak): plannedBreak.plannedInterval.end
            }
        }

        /// The planned block or break, or `nil` for a meeting or the running block.
        public var plannedItem: PlannedItem? {
            switch self {
            case .item: nil
            case let .planned(block): .block(block)
            case let .plannedBreak(plannedBreak): .plannedBreak(plannedBreak)
            }
        }

        /// Unique on the day.
        public var id: String {
            switch self {
            case let .item(item): item.id
            case let .planned(block): "planned \(block.id)"
            case let .plannedBreak(plannedBreak): "planned break \(plannedBreak.id)"
            }
        }
    }

    /// The expanded panel's "Today" at `moment`: the meetings and the running
    /// block of ``ahead(of:)``, the blocks of `planned` that are still
    /// planned and not over at `moment`, and the breaks of `breaks` never
    /// started and not over at `moment`, in time order. With no planned item
    /// it is ``ahead(of:)`` alone.
    func rows(ahead moment: Date, planned: [TimeBlock], breaks: [TimeBlock] = []) -> [Row] {
        let blocks = planned.filter { $0.isPlanned && $0.plannedInterval.end > moment }.map(Row.planned)
        let pauses = breaks.filter { !$0.isStarted && $0.plannedInterval.end > moment }.map(Row.plannedBreak)
        return (ahead(of: moment).map(Row.item) + blocks + pauses).sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// The lane each of `spans` is drawn in on Today's timeline, the spans in
    /// the order of their starts, and how many lanes its group has. A group
    /// is a run of spans that overlap one another, directly or through
    /// others. Each span takes the first lane free at its start. Each time
    /// counts as the minute it lies in, see
    /// ``Foundation/Date/startOfMinute``, as the plan reads it: a span that
    /// ends a few seconds into the minute where the next starts, as the
    /// running block does, only touches it and shares its lane. A minute
    /// more overlaps.
    static func lanes(of spans: [(start: Date, end: Date)]) -> [(lane: Int, lanes: Int)] {
        var places: [(lane: Int, lanes: Int)] = []
        var ends: [Date] = []
        var groupStart = 0
        var groupEnd = Date.distantPast
        func closeGroup(before index: Int) {
            for member in groupStart ..< index {
                places[member].lanes = ends.count
            }
            ends = []
            groupStart = index
        }
        for (index, span) in spans.enumerated() {
            let start = span.start.startOfMinute, end = span.end.startOfMinute
            if start >= groupEnd {
                closeGroup(before: index)
            }
            if let free = ends.firstIndex(where: { $0 <= start }) {
                places.append((free, 1))
                ends[free] = end
            } else {
                places.append((ends.count, 1))
                ends.append(end)
            }
            groupEnd = max(groupEnd, end)
        }
        closeGroup(before: spans.count)
        return places
    }
}
