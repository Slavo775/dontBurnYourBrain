import Foundation
import Observation
import SwiftData

/// What is chosen on Today's timeline, a planned block, a planned break, a
/// meeting or a free stretch, and what each key does with it.
///
/// Nothing is chosen at first, so no key acts on an item before an arrow key
/// chose one. The arrow keys choose the item or free stretch before or
/// after, in time order, free stretches outside the working hours too. ⌥ and
/// an arrow key move the chosen item by ``DayPlanner/step``, ⇧ and an arrow
/// key change its length by as much, and Delete removes it. Return opens the
/// chosen item's form. I on a chosen planned block opens the form of a new
/// item inside it, see ``insert(into:at:now:)``. Escape chooses nothing.
///
/// A chosen free stretch holds a ``selection``: a step long at first, at its
/// earliest start, see ``PlanningDay/Opening/earliestStart``. ⇧ and an arrow
/// key make it shorter or longer, and ⌥ and an arrow key move it, by
/// ``DayPlanner/step`` within the stretch. Return opens the form of a new
/// item on it, as a click at its start does, or, once ⇧ stretched it, as a
/// drag over it does. A click and a drag choose the same way.
///
/// A meeting is among the items while it offers something, see
/// ``MeetingOffer/step`` and ``MeetingOffer/attendances``, and so is a
/// meeting he is not going to, see ``MeetingDay/skipped``. Return on it adds
/// it or counts it, as its button does, and Delete asks to remove it from
/// tracked time once it was added or counted. Otherwise Delete marks it "Not
/// going" and ⇧Delete "Not going to any" when it repeats. Return on a
/// skipped meeting takes it back, "Going after all". Nothing moves it or
/// changes its length. The meeting stays chosen after each of these, as
/// after a click on its button.
///
/// A click, a drag, a form and a VoiceOver action change the plan through
/// the same calls as the keys, so what is chosen afterwards is the same on
/// every path: the new item after an add, the item after a move or a change
/// of length, and nothing after a removal. Every change goes through
/// ``DayPlanner`` at the moment given and throws what it refuses.
@MainActor
@Observable
public final class PlanChoice {
    /// A planned item or a free stretch on the timeline.
    public enum Item: Hashable {
        /// A planned block, by its identifier.
        case block(PersistentIdentifier)
        /// A planned break, by its identifier.
        case plannedBreak(PersistentIdentifier)
        /// A meeting that offers something, or one he is not going to, by
        /// its ``CalendarEvent/key``.
        case meeting(String)
        /// A free stretch, by its ``PlanningDay/Opening/id``.
        case opening(Date)
    }

    /// What a key asks of the timeline.
    public enum Intent: Sendable {
        /// ↑: the item before.
        case previous
        /// ↓: the item after.
        case next
        /// ⌥↑: the chosen item, or the selection, a step earlier.
        case moveEarlier
        /// ⌥↓: the chosen item, or the selection, a step later.
        case moveLater
        /// ⇧↑: the chosen item, or the selection, a step shorter.
        case shorter
        /// ⇧↓: the chosen item, or the selection, a step longer.
        case longer
        /// Delete or Fn-Delete: the chosen item removed, or the chosen
        /// meeting removed from tracked time once asked, or else marked "Not going".
        case remove
        /// ⇧Delete: the chosen repeating meeting marked "Not going to any".
        /// On anything else, as Delete.
        case removeSeries
        /// Return or Space: the chosen item's form, the form of a new item
        /// on the selection, or the chosen meeting added or counted.
        case open
        /// I: the form of a new item inside the chosen planned block, see
        /// ``PlanChoice/insert(into:at:now:)``.
        case insert
        /// Escape: nothing chosen.
        case dismiss
    }

    /// What the timeline does after an ``Intent``.
    public enum Outcome {
        /// Nothing: the key passes on.
        case ignored
        /// The choice or the selection changed.
        case chosen
        /// The plan changed.
        case planned
        /// The chosen item's form opens.
        case edit(PlannedItem)
        /// The form of a new item opens, on the selection.
        case add(NewPlanItem)
        /// The chosen meeting's step: added or counted in the offer's
        /// workspace, or in one its menu offers when it has none, or removed
        /// from tracked time after one confirmation.
        case meeting(MeetingStep, MeetingOffer)
        /// The chosen meeting marked "Not going", "Not going to any" or
        /// "Going after all", at once.
        case attendance(Attendance, CalendarEvent)
    }

    /// The item or free stretch the keys act on, or `nil`.
    public private(set) var item: Item?
    /// The part of the chosen free stretch a new item takes, or `nil` while
    /// no free stretch is chosen.
    public private(set) var selection: DateInterval?
    /// Whether ⇧ or a drag set the selection's length, so the form takes it.
    private var isStretched = false

    /// Nothing chosen.
    public init() {}

    /// The planned items, the meetings that offer something, those he is
    /// not going to, and the free stretches of `day` in time order, as the
    /// arrow keys go through them. Items that start together keep that order.
    public static func items(of day: PlanningDay) -> [Item] {
        let blocks = day.plan.blocks.map { (start: $0.plannedStart, item: Item.block($0.id)) }
        let breaks = day.plan.breaks.map { (start: $0.plannedStart, item: Item.plannedBreak($0.id)) }
        let meetings = day.meetingOffers.offers.filter(offersSomething).map(\.meeting)
            .map { (start: $0.start, item: Item.meeting($0.key)) }
        let skipped = day.timeOff.day.skipped.map { (start: $0.start, item: Item.meeting($0.key)) }
        return (blocks + breaks + meetings + skipped + day.openings.map { ($0.interval.start, Item.opening($0.id)) })
            .enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element.item)
    }

    /// The planned block of `day` that `item` names, or `nil` for anything else.
    public static func block(_ item: Item?, in day: PlanningDay) -> TimeBlock? {
        guard case let .block(id) = item else { return nil }
        return day.plan.blocks.first { $0.id == id }
    }

    /// The planned item of `day` that `item` names, or `nil` for a free
    /// stretch or an item no longer planned.
    public static func planned(_ item: Item?, in day: PlanningDay) -> PlannedItem? {
        switch item {
        case .block: block(item, in: day).map(PlannedItem.block)
        case let .plannedBreak(id): day.plan.breaks.first { $0.id == id }.map(PlannedItem.plannedBreak)
        case .meeting, .opening, nil: nil
        }
    }

    /// Takes `intent` on `day` at `now`, changing the plan with `planner`.
    /// Throws what `planner` refuses, and nothing changes then.
    public func press(_ intent: Intent, on day: PlanningDay, planner: DayPlanner, now: Date) throws -> Outcome {
        let items = Self.items(of: day)
        let chosen = item.flatMap { items.contains($0) ? $0 : nil }
        let opening = day.openings.first { .opening($0.id) == chosen }
        if let meeting = Self.meeting(chosen, in: day), let outcome = Self.outcome(of: intent, on: meeting) {
            return outcome
        }
        if let skipped = Self.skipped(chosen, in: day), let outcome = Self.outcome(of: intent, onSkipped: skipped) {
            return outcome
        }
        switch intent {
        case .previous, .next:
            return go(later: intent == .next, through: items, from: chosen, on: day)
        case .moveEarlier, .moveLater, .shorter, .longer, .remove, .removeSeries:
            if let planned = Self.planned(chosen, in: day) {
                try change(planned, as: intent, on: day, planner: planner, now: now)
                return .planned
            }
            guard let opening, intent != .remove, intent != .removeSeries else { return .ignored }
            reselect(as: intent, in: opening)
        case .open, .insert:
            return form(as: intent, chosen: chosen, in: opening, on: day, now: now)
        case .dismiss:
            guard chosen != nil else { return .ignored }
            clear()
        }
        return .chosen
    }

    /// Chooses the item of `items` after `chosen` when `later`, otherwise
    /// the one before, stopping at both ends, or the first or the last one
    /// with nothing chosen.
    private func go(later: Bool, through items: [Item], from chosen: Item?, on day: PlanningDay) -> Outcome {
        guard !items.isEmpty else { return .ignored }
        let index = chosen.flatMap(items.firstIndex).map { later ? min($0 + 1, items.count - 1) : max($0 - 1, 0) }
        choose(items[index ?? (later ? 0 : items.count - 1)], on: day)
        return .chosen
    }

    /// The form `intent` opens at `now`: Return's, of the `chosen` item or
    /// of a new item on the selection in `opening`, or I's, of a new item
    /// inside the chosen planned block.
    private func form(
        as intent: Intent, chosen: Item?, in opening: PlanningDay.Opening?, on day: PlanningDay, now: Date,
    ) -> Outcome {
        if intent == .insert {
            return Self.block(chosen, in: day).flatMap { insert(into: $0, now: now) }.map(Outcome.add) ?? .ignored
        }
        if let planned = Self.planned(chosen, in: day) {
            open(planned)
            return .edit(planned)
        }
        guard let opening else { return .ignored }
        return .add(newItem(in: opening))
    }

    /// Chooses the part of `opening` a click at `moment` lies in, a step
    /// long, and returns the new item a click there adds, of its default length.
    public func click(at moment: Date, in opening: PlanningDay.Opening) -> NewPlanItem {
        select(opening.span(from: moment, to: moment), in: opening, isStretched: false)
        return newItem(in: opening)
    }

    /// Chooses the part of `opening` a drag from `press` to `pointer` draws,
    /// see ``PlanningDay/Opening/span(from:to:)``, and returns the new item
    /// it adds, of the length drawn.
    public func draw(from press: Date, to pointer: Date, in opening: PlanningDay.Opening) -> NewPlanItem {
        select(opening.span(from: press, to: pointer), in: opening, isStretched: true)
        return newItem(in: opening)
    }

    /// Chooses `opening` with its first selection, and returns the new item
    /// its start takes, a break when `isBreak`, as VoiceOver's "Add block…"
    /// and "Add break…" ask.
    public func ask(_ opening: PlanningDay.Opening, isBreak: Bool) -> NewPlanItem {
        choose(opening)
        var item = newItem(in: opening)
        item.isBreak = isBreak
        return item
    }

    /// Chooses `item` and moves it by `minutes` on `day` at `now`, later when positive.
    public func move(_ item: PlannedItem, by minutes: Int, on day: PlanningDay, planner: DayPlanner, now: Date) throws {
        open(item)
        let start = item.plannedStart + TimeInterval(minutes * 60)
        switch item {
        case let .block(block): try planner.move(block, to: start, on: day.plan.day, now: now)
        case let .plannedBreak(plannedBreak): try planner.move(plannedBreak, to: start, on: day.plan.day, now: now)
        }
    }

    /// Chooses `item` and changes its length by `minutes` on `day` at `now`,
    /// longer when positive.
    public func changeLength(
        of item: PlannedItem,
        by minutes: Int,
        on day: PlanningDay,
        planner: DayPlanner,
        now: Date,
    ) throws {
        open(item)
        let length = item.plannedMinutes + minutes
        switch item {
        case let .block(block): try planner.changeLength(of: block, to: length, on: day.plan.day, now: now)
        case let .plannedBreak(plannedBreak):
            try planner.changeLength(of: plannedBreak, to: length, on: day.plan.day, now: now)
        }
    }

    /// Removes `item` and chooses nothing.
    public func remove(_ item: PlannedItem, planner: DayPlanner) throws {
        clear()
        switch item {
        case let .block(block): try planner.remove(block)
        case let .plannedBreak(plannedBreak): try planner.remove(plannedBreak)
        }
    }

    /// Chooses `item`, whose form opens.
    public func open(_ item: PlannedItem) {
        switch item {
        case let .block(block): self.item = .block(block.id)
        case let .plannedBreak(plannedBreak): self.item = .plannedBreak(plannedBreak.id)
        }
        selection = nil
        isStretched = false
    }

    /// Chooses `meeting`, as a click on its button or its VoiceOver action does.
    public func choose(_ meeting: CalendarEvent) {
        item = .meeting(meeting.key)
        selection = nil
        isStretched = false
    }

    /// Chooses nothing, as when another day shows.
    public func clear() {
        item = nil
        selection = nil
        isStretched = false
    }

    /// Chooses `item` of `day`, a free stretch with its first selection.
    private func choose(_ item: Item, on day: PlanningDay) {
        if case .opening = item, let opening = day.openings.first(where: { .opening($0.id) == item }) {
            choose(opening)
        } else {
            self.item = item
            selection = nil
            isStretched = false
        }
    }

    /// Chooses `opening` with a step at its earliest start selected, or all
    /// its room has when it is shorter, see ``PlanningDay/Opening/room``.
    private func choose(_ opening: PlanningDay.Opening) {
        let start = opening.earliestStart
        let end = min(start + TimeInterval(DayPlanner.step * 60), opening.room.end)
        select(DateInterval(start: start, end: end), in: opening, isStretched: false)
    }

    private func select(_ span: DateInterval, in opening: PlanningDay.Opening, isStretched: Bool) {
        item = .opening(opening.id)
        selection = span
        self.isStretched = isStretched
    }

    /// The selection in `opening`, or its first one when the selection no
    /// longer lies inside its room, see ``PlanningDay/Opening/room``, as after
    /// ``DayPlan/now`` moved past its start. A drawn one may lie over the
    /// planned blocks in its ``PlanningDay/Opening/reachRoom`` when it `reaches`.
    private func currentSelection(in opening: PlanningDay.Opening, reaches: Bool = false) -> DateInterval {
        let low = reaches ? opening.earliestReach : opening.earliestStart
        let high = reaches ? opening.reachRoom.end : opening.room.end
        if let selection, selection.start >= low, selection.end <= high {
            return selection
        }
        choose(opening)
        return selection ?? opening.interval
    }

    /// Moves or stretches the selection in `opening` by a step, as `intent`
    /// asks, never out of the stretch's room, see ``PlanningDay/Opening/room``,
    /// and never shorter than a step unless the room is.
    private func reselect(as intent: Intent, in opening: PlanningDay.Opening) {
        let step = TimeInterval(DayPlanner.step * 60)
        let span = currentSelection(in: opening)
        let low = opening.earliestStart, high = opening.room.end
        var start = span.start, end = span.end
        switch intent {
        case .moveEarlier:
            let shift = min(step, start.timeIntervalSince(low))
            start -= shift
            end -= shift
        case .moveLater:
            let shift = min(step, high.timeIntervalSince(end))
            start += shift
            end += shift
        case .shorter:
            end = max(end - step, min(start + step, high))
            isStretched = true
        case .longer:
            end = min(end + step, high)
            isStretched = true
        case .previous, .next, .remove, .removeSeries, .open, .insert, .dismiss:
            break
        }
        selection = DateInterval(start: start, end: end)
    }

    /// The new item the selection in `opening` adds: as a click at its start,
    /// or, once stretched, of its length, which a drag may have drawn over a
    /// planned block.
    private func newItem(in opening: PlanningDay.Opening) -> NewPlanItem {
        let span = currentSelection(in: opening, reaches: true)
        return NewPlanItem(
            start: span.start, minutes: isStretched ? Int(span.duration / 60) : nil,
            end: max(opening.interval.end, span.end),
        )
    }

    /// Changes the chosen `item` as `intent` asks: a step earlier or later,
    /// shorter or longer, or removed.
    private func change(
        _ item: PlannedItem,
        as intent: Intent,
        on day: PlanningDay,
        planner: DayPlanner,
        now: Date,
    ) throws {
        switch intent {
        case .moveEarlier, .moveLater:
            let minutes = intent == .moveLater ? DayPlanner.step : -DayPlanner.step
            try move(item, by: minutes, on: day, planner: planner, now: now)
        case .shorter, .longer:
            let minutes = intent == .longer ? DayPlanner.step : -DayPlanner.step
            try changeLength(of: item, by: minutes, on: day, planner: planner, now: now)
        case .remove, .removeSeries:
            try remove(item, planner: planner)
        case .previous, .next, .open, .insert, .dismiss:
            break
        }
    }
}
