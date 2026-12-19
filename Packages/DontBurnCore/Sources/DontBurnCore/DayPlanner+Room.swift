import Foundation
import SwiftData

public extension DayPlanner {
    /// The days ``makeRoom(for:now:)`` reads meetings for at `now`, in
    /// `calendar`: from the midnight that starts the day that holds `now` to
    /// the end of that day, or of the last later day with a planned block or
    /// break that has not started, or that meetings hid.
    func roomInterval(from now: Date, in calendar: Calendar) throws -> DateInterval {
        let today = MeetingDay.bounds(ofDayContaining: now, in: calendar)
        let start = today.start
        let planned = TimeBlockState.planned.rawValue
        let hidden = TimeBlockState.hidden.rawValue
        let work = TimeEntryKind.work.rawValue
        let pause = TimeEntryKind.break.rawValue
        var latest = FetchDescriptor<TimeBlock>(
            predicate: #Predicate {
                ($0.kindRaw == work || $0.kindRaw == pause) && ($0.stateRaw == planned || $0.stateRaw == hidden)
                    && $0.plannedStart >= start
            },
            sortBy: [SortDescriptor(\.plannedStart, order: .reverse)],
        )
        latest.fetchLimit = 1
        let last = try context.fetch(latest).first.map {
            MeetingDay.bounds(ofDayContaining: $0.plannedStart, in: calendar).end
        }
        return DateInterval(start: start, end: max(today.end, last ?? today.end))
    }

    /// Brings the plan of `days`, from the first to the last, to what their
    /// meetings leave of it at `now`, saves only when that changed anything,
    /// and returns what took time for meetings, which ``undo(_:)`` puts back,
    /// or `nil` when none did, as when it only gave time back.
    ///
    /// Only a meeting that counts takes time: one of ``MeetingDay/meetings``,
    /// so not declined, not free with nobody else invited, not all day, no
    /// Out of office entry and not "Not going", and not during time off of
    /// its workspace, see ``TimeOffDay/counts(_:)``, unless he worked anyway.
    /// One with no key takes none. A meeting under way or over takes its
    /// whole time too, and a part that ends before `now` is then missed. It
    /// takes time only when it overlaps in whole minutes, as
    /// ``DayPlan/obstacle(for:)`` reads it, so one that only touches a block
    /// or break a few seconds into a minute takes none and changes nothing.
    ///
    /// The time a meeting takes from a planned block, or a planned break, is
    /// cut out, as ``insert(_:on:now:)`` cuts: the original's record keeps the
    /// first part, a copy takes each later one, and a part shorter than
    /// ``step`` in whole minutes, as ``partMinutes(of:)`` counts it, is
    /// dropped. Each part's length is counted as
    /// ``partMinutes(of:)`` counts it, so a part, the time given back too,
    /// ends in the minute its time does, never a minute into what starts
    /// there. When no part is left, the original's record is
    /// hidden, see ``TimeBlockState/hidden``, and never deleted. Each part remembers the
    /// original's identifier, start and length, and the meetings. Only a
    /// block or break that has not started and ends after `now` starts
    /// making room, and never the running block, a meeting slot, a block
    /// whose meeting's room he undid for that meeting, or another planned
    /// item.
    ///
    /// The parts are always made again from the original, so a meeting that
    /// went gives its time back, the dropped parts too, and all of an
    /// original shorter than ``step``, with no drop, a moved one gives
    /// back first and takes room at its new time, and running it twice
    /// changes nothing the second time. Parts that started stay as they are:
    /// those after the last of them make room from its planned end, and those
    /// before it only forget. Once no meeting takes time from it, every part
    /// forgets. Two parts that cover the same time, as two Macs may each make
    /// before they sync, become one: the one whose identifier sorts first as
    /// text stays. A plan item that lies in the original's time now, in a gap
    /// a meeting or a dropped part left, keeps its time too. A day not among
    /// `days` is left alone. When a save fails, nothing changes.
    @discardableResult
    func makeRoom(for days: [MeetingDay], now: Date) throws -> RoomAdjustment? {
        guard let first = days.first, let last = days.last else { return nil }
        let window = DateInterval(start: first.bounds.start, end: max(first.bounds.start, last.bounds.end))
        let readings = try days.map { day in
            try (day: day, meetings: countedMeetings(of: day), plan: DayPlan(day, in: context, now: now))
        }
        var adjustment = Adjustment()
        for group in try groups(in: window, now: now) {
            let reading = readings.first { $0.day.bounds.start <= group.start && group.start < $0.day.bounds.end }
            guard let reading else { continue }
            settle(group, meetings: reading.meetings, plan: reading.plan, into: &adjustment)
        }
        guard adjustment.changed else { return nil }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        guard !adjustment.meetings.isEmpty else { return nil }
        return RoomAdjustment(
            meetings: adjustment.meetings.values.sorted { $0.start < $1.start }, before: adjustment.before,
            after: adjustment.after.map(PlanRecord.init), undone: adjustment.undone,
        )
    }
}

/// One original block or break and its parts, as ``DayPlanner/makeRoom(for:now:)`` reads them.
private struct RoomGroup {
    /// The original's identifier, which its own record keeps.
    let id: UUID
    /// Where the original was planned to start.
    let start: Date
    /// How long it was planned for, in minutes.
    let minutes: Int
    /// Its parts, started or not, hidden too.
    let parts: [TimeBlock]
    /// Whether it is a plain item in no parts yet, which starts making room only for a meeting.
    let isNew: Bool

    /// The original's planned time.
    var interval: DateInterval {
        DateInterval(start: start, duration: TimeInterval(max(minutes, 0)) * 60)
    }

    /// Whether `one` takes a part before `other`: the original's record
    /// first, then by planned start, then by identifier as text.
    func comesFirst(_ one: TimeBlock, _ other: TimeBlock) -> Bool {
        if (one.id == id) != (other.id == id) {
            return one.id == id
        }
        if one.plannedStart != other.plannedStart {
            return one.plannedStart < other.plannedStart
        }
        return one.id.uuidString < other.id.uuidString
    }
}

/// What one original becomes, see ``DayPlanner/makeRoom(for:now:)``.
private struct RoomLayout {
    /// The meetings that take time from it.
    let cutting: [CalendarEvent]
    /// The times its parts that have not started take, in order.
    let parts: [DateInterval]
    /// Its parts that take them, in order, then those left over.
    let managed: [TimeBlock]
    /// Its parts that have not started and lie before one that did, which forget.
    let forgetting: [TimeBlock]
    /// Its parts that started.
    let started: [TimeBlock]
    /// What each part remembers, or `nil` once no meeting takes time from it.
    let memory: RoomMemory?
}

/// What one run of ``DayPlanner/makeRoom(for:now:)`` changed so far.
private struct Adjustment {
    var changed = false
    /// The meetings that took time, by key.
    var meetings: [String: DateInterval] = [:]
    var before: [PlanRecord] = []
    var after: [TimeBlock] = []
    var undone: [UUID: Set<String>] = [:]
}

private extension DayPlanner {
    /// The meetings of `day` that take time from its plan, see ``makeRoom(for:now:)``.
    func countedMeetings(of day: MeetingDay) throws -> [CalendarEvent] {
        let timeOff = try TimeOffDay(day, in: context).withoutWorkedAnyway
        return day.meetings.filter { !$0.key.isEmpty && timeOff.counts($0) }
    }

    /// Every original whose start lies in `window`: each with parts, and
    /// each plain planned block or break not started that ends after `now`.
    func groups(in window: DateInterval, now: Date) throws -> [RoomGroup] {
        let from = window.start
        let until = window.end
        let work = TimeEntryKind.work.rawValue
        let pause = TimeEntryKind.break.rawValue
        let planned = TimeBlockState.planned.rawValue
        let remembered = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { block in
            if let start = block.roomOriginalStart {
                start >= from && start < until
            } else {
                false
            }
        })).filter { $0.kind == .work || $0.kind == .break }
        let byOriginal = Dictionary(grouping: remembered) { $0.roomOriginalID }
        let parted = byOriginal.compactMap { id, parts -> RoomGroup? in
            guard let id, let first = parts.min(by: { $0.id.uuidString < $1.id.uuidString }),
                  let start = first.roomOriginalStart, let minutes = first.roomOriginalMinutes
            else { return nil }
            return RoomGroup(id: id, start: start, minutes: minutes, parts: parts, isNew: false)
        }
        let plain = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate {
            ($0.kindRaw == work || $0.kindRaw == pause) && $0.stateRaw == planned && $0.plannedStart >= from
                && $0.plannedStart < until
        })).filter { $0.roomOriginalID == nil && $0.plannedInterval.end > now }
        return parted + plain.map {
            RoomGroup(id: $0.id, start: $0.plannedStart, minutes: $0.plannedMinutes, parts: [$0], isNew: true)
        }
    }

    /// Brings `group` to what `meetings` leave of it, beside the other items
    /// of `plan`, and notes what changed in `adjustment`.
    func settle(_ group: RoomGroup, meetings: [CalendarEvent], plan: DayPlan, into adjustment: inout Adjustment) {
        guard let layout = layout(of: group, meetings: meetings, plan: plan) else { return }
        let before = (layout.managed + layout.forgetting).map(PlanRecord.init)
        let shown = layout.managed.filter(\.isPlanned).map(\.plannedInterval)
        let (changed, after) = apply(layout, to: group)
        guard changed else { return }
        adjustment.changed = true
        // A meeting took time when time the parts showed is no longer among them.
        let lost = shown.flatMap { DayPlan.stretches(of: $0, outside: layout.parts) }
        let taking = layout.cutting.filter { meeting in
            lost.contains { overlapInMinutes(meeting.start, meeting.end, $0) }
        }
        guard !taking.isEmpty else { return }
        for meeting in taking {
            adjustment.meetings[meeting.key] = meeting.span
        }
        adjustment.before += before
        adjustment.after += after
        let keys = Set(taking.map(\.key))
        for record in before {
            adjustment.undone[record.id, default: []].formUnion(keys)
        }
    }

    /// What `group` becomes beside the other items of `plan`, or `nil` for
    /// a plain item that no meeting of `meetings` takes time from.
    func layout(of group: RoomGroup, meetings: [CalendarEvent], plan: DayPlan) -> RoomLayout? {
        let original = group.interval
        let started = group.parts.filter { !$0.isPlanned && !$0.isHidden }
        let floor = min(max(started.map(\.plannedEndBeforeStart).max() ?? original.start, original.start), original.end)
        let region = DateInterval(start: floor, end: original.end)
        let undone = group.parts.reduce(into: Set<String>()) { $0.formUnion(roomKeys($1.roomUndoneKeys)) }
        let kept = meetings.filter { !undone.contains($0.key) }
        let cutting = kept.filter { overlapInMinutes($0.start, $0.end, region) }
        if group.isNew, cutting.isEmpty {
            return nil
        }
        let own = Set(group.parts.map(\.id))
        let items = (plan.blocks + plan.breaks).filter { !own.contains($0.id) }.map(\.plannedInterval)
        // While a meeting takes time, every meeting and item bounds the parts to the second, so a part
        // ends where one it only touches in whole minutes starts. Once none does, only what overlaps the
        // original in whole minutes does, so a touch never shortens what comes back.
        let others = cutting.isEmpty
            ? items.filter { overlapInMinutes($0.start, $0.end, region) }
            : items + kept.map(\.span)
        let keys = Set(cutting.map(\.key))
        let stretches = DayPlan.stretches(of: region, outside: others)
        // A part under a step in whole minutes is dropped only while a meeting takes time. Once none
        // does, all of it comes back, its whole time even when another item now lies over all of it.
        // Only a stretch of seconds within one minute, which would be a part of no minute, stays out,
        // the time left after a started part too.
        let back = stretches.filter { Self.partMinutes(of: $0) > 0 }
        let parts = cutting.isEmpty
            ? (back.isEmpty && Self.partMinutes(of: region) > 0 ? [region] : back)
            : stretches.filter(Self.isKept)
        return RoomLayout(
            cutting: cutting,
            parts: parts,
            managed: group.parts.filter { $0.isHidden || ($0.isPlanned && $0.plannedStart >= floor) }
                .sorted(by: group.comesFirst),
            forgetting: group.parts.filter { $0.isPlanned && $0.plannedStart < floor },
            started: started,
            memory: keys.isEmpty ? nil : RoomMemory(group: group, keys: roomText(keys), undone: roomText(undone)),
        )
    }

    /// Gives `layout` to the records of `group`, unsaved, and returns
    /// whether anything changed and the records left that had not started.
    func apply(_ layout: RoomLayout, to group: RoomGroup) -> (changed: Bool, after: [TimeBlock]) {
        var changed = false
        var after = layout.forgetting
        for (index, part) in layout.parts.enumerated() {
            let record: TimeBlock
            if index < layout.managed.count {
                record = layout.managed[index]
            } else if let template = layout.managed.first ?? group.parts.first {
                record = copy(of: template)
                changed = true
            } else {
                continue
            }
            changed = record.take(part, state: .planned, memory: layout.memory) || changed
            after.append(record)
        }
        for record in layout.managed.dropFirst(layout.parts.count) {
            // The original's record is never deleted: it waits hidden while it remembers what took
            // its time, and is planned at its own time once nothing does.
            if record.id == group.id {
                let state: TimeBlockState = layout.memory == nil ? .planned : .hidden
                changed = record.take(group.interval, state: state, memory: layout.memory) || changed
                after.append(record)
            } else {
                context.delete(record)
                changed = true
            }
        }
        // The parts before a started one forget, and every part once no meeting takes time.
        let forgetting = layout.forgetting + (layout.memory == nil ? layout.started : [])
        for record in forgetting where record.roomOriginalID != nil {
            record.forgetRoom()
            changed = true
        }
        return (changed, after)
    }

    /// A new part of `template`, unsaved: the same kind, workspace, project,
    /// issue in a link of its own, rhythm, preset and note.
    func copy(of template: TimeBlock) -> TimeBlock {
        let copy = TimeBlock(
            workspace: template.workspace, plannedStart: template.plannedStart, plannedMinutes: template.plannedMinutes,
        )
        copy.kindRaw = template.kindRaw
        context.insert(copy)
        copy.take(from: template)
        return copy
    }
}

/// What every part of one original remembers while meetings take time from it.
private struct RoomMemory {
    let id: UUID
    let start: Date
    let minutes: Int
    let keys: String?
    let undone: String?

    init(group: RoomGroup, keys: String?, undone: String?) {
        id = group.id
        start = group.start
        minutes = group.minutes
        self.keys = keys
        self.undone = undone
    }
}

private extension TimeBlock {
    /// Takes `time`, its length counted as ``DayPlanner/partMinutes(of:)``
    /// counts it, `state` and `memory`, or forgets with `nil`, and returns
    /// whether anything changed.
    func take(_ time: DateInterval, state: TimeBlockState, memory: RoomMemory?) -> Bool {
        let minutes = DayPlanner.partMinutes(of: time)
        let isSame = plannedStart == time.start && plannedMinutes == minutes && stateRaw == state.rawValue
            && roomOriginalID == memory?.id && roomOriginalStart == memory?.start
            && roomOriginalMinutes == memory?.minutes && roomMeetingKeys == memory?.keys
            && (memory == nil || roomUndoneKeys == memory?.undone)
        guard !isSame else { return false }
        plannedStart = time.start
        plannedMinutes = minutes
        stateRaw = state.rawValue
        roomOriginalID = memory?.id
        roomOriginalStart = memory?.start
        roomOriginalMinutes = memory?.minutes
        roomMeetingKeys = memory?.keys
        if let memory {
            roomUndoneKeys = memory.undone
        }
        return true
    }

    /// Where it was planned to end before it started: its planned time as
    /// it was then, kept by ``TimerEngine/start(planned:at:)``, or its own.
    var plannedEndBeforeStart: Date {
        let start = keptPlannedStart ?? plannedStart
        let minutes = keptPlannedMinutes ?? plannedMinutes
        return start.addingTimeInterval(TimeInterval(max(minutes, 0)) * 60)
    }
}

private extension CalendarEvent {
    /// Its time, from its start to its end.
    var span: DateInterval {
        DateInterval(start: start, end: max(start, end))
    }
}
