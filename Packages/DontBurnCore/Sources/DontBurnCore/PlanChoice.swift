import Foundation
import Observation
import SwiftData

/// What is chosen on Today's timeline, a planned block or a free gap, and
/// what each key does with it.
///
/// Nothing is chosen at first, so no key acts on a block before an arrow key
/// chose one. The arrow keys choose the block or gap before or after, in time
/// order. ⌥ and an arrow key move the chosen block by ``DayPlanner/step``, ⇧
/// and an arrow key change its length by as much, and Delete removes it.
/// Return opens the chosen block's form, or the chosen gap's popover, which
/// asks for a workspace. Escape chooses nothing, or closes the popover.
///
/// A click, a drag and a VoiceOver action change the plan through the same
/// calls as the keys, so what is chosen afterwards is the same on every path:
/// the new block after an add, the block after a move or a change of length,
/// and nothing after a removal. Every change goes through ``DayPlanner`` at
/// the moment given and throws what it refuses. One object holds the whole
/// choice, so a popover that closes never writes an earlier choice back.
@MainActor
@Observable
public final class PlanChoice {
    /// A planned block or a free gap on the timeline.
    public enum Item: Hashable {
        /// A planned block, by its identifier.
        case block(PersistentIdentifier)
        /// A free gap, by its ``PlanningDay/Opening/id``.
        case opening(Date)
    }

    /// What a key asks of the timeline.
    public enum Intent: Sendable {
        /// ↑: the item before, or the workspace above in the popover.
        case previous
        /// ↓: the item after, or the workspace below in the popover.
        case next
        /// ⌥↑: the chosen block a step earlier.
        case moveEarlier
        /// ⌥↓: the chosen block a step later.
        case moveLater
        /// ⇧↑: the chosen block a step shorter.
        case shorter
        /// ⇧↓: the chosen block a step longer.
        case longer
        /// Delete or Fn-Delete: the chosen block removed.
        case remove
        /// Return or Space: the chosen block's form, the chosen gap's popover,
        /// or, in the popover, the chosen workspace's block added.
        case open
        /// Escape: nothing chosen, or the popover closed.
        case dismiss
    }

    /// What the timeline does after an ``Intent``.
    public enum Outcome {
        /// Nothing: the key passes on.
        case ignored
        /// The choice or the popover changed.
        case chosen
        /// The plan changed.
        case planned
        /// The chosen block's form opens.
        case edit(TimeBlock)
    }

    /// The block or gap the keys act on, or `nil`.
    public private(set) var item: Item?
    /// The gap whose popover is open, by its ``PlanningDay/Opening/id``, or `nil`.
    public private(set) var asking: Date?
    /// The workspace the popover's arrow keys have chosen, by its place in
    /// the gap's ``PlanningDay/Opening/offers``.
    public private(set) var offer = 0

    /// Nothing chosen, and no popover open.
    public init() {}

    /// The blocks and gaps of `day` in time order, as the arrow keys go through them.
    public static func items(of day: PlanningDay) -> [Item] {
        let blocks = day.plan.blocks.map { (start: $0.plannedStart, item: Item.block($0.id)) }
        return (blocks + day.openings.map { ($0.interval.start, Item.opening($0.id)) })
            .sorted { $0.start < $1.start }
            .map(\.item)
    }

    /// The planned block of `day` that `item` names, or `nil` for a gap or a
    /// block no longer planned.
    public static func block(_ item: Item?, in day: PlanningDay) -> TimeBlock? {
        guard case let .block(id) = item else { return nil }
        return day.plan.blocks.first { $0.id == id }
    }

    /// Takes `intent` on `day` at `now`, changing the plan with `planner`.
    /// An open popover takes the keys first, see ``Intent``. Throws what
    /// `planner` refuses, and nothing changes then but a popover that closed.
    public func press(_ intent: Intent, on day: PlanningDay, planner: DayPlanner, now: Date) throws -> Outcome {
        if let opening = askedOpening(in: day) {
            return try press(intent, offering: opening, on: day, planner: planner, now: now)
        }
        let items = Self.items(of: day)
        let chosen = item.flatMap { items.contains($0) ? $0 : nil }
        switch intent {
        case .previous, .next:
            guard !items.isEmpty else { return .ignored }
            let later = intent == .next
            let index = chosen.flatMap(items.firstIndex).map { later ? min($0 + 1, items.count - 1) : max($0 - 1, 0) }
            item = items[index ?? (later ? 0 : items.count - 1)]
        case .moveEarlier, .moveLater, .shorter, .longer, .remove:
            guard let block = Self.block(chosen, in: day) else { return .ignored }
            try change(block, as: intent, on: day, planner: planner, now: now)
            return .planned
        case .open:
            if let block = Self.block(chosen, in: day) {
                open(block)
                return .edit(block)
            }
            guard let opening = day.openings.first(where: { .opening($0.id) == chosen }) else { return .ignored }
            ask(opening)
        case .dismiss:
            guard chosen != nil else { return .ignored }
            item = nil
        }
        return .chosen
    }

    /// Chooses `opening` and opens its popover, with its first workspace chosen.
    public func ask(_ opening: PlanningDay.Opening) {
        item = .opening(opening.id)
        asking = opening.id
        offer = 0
    }

    /// Closes the popover of the gap `opening`, the ``PlanningDay/Opening/id``,
    /// when it is the open one. The choice stays.
    public func closeOffer(of opening: Date) {
        if asking == opening {
            asking = nil
        }
    }

    /// Adds the block `offer` names on `day` at `now`, closes the popover,
    /// and chooses the new block.
    public func add(_ offer: PlanningDay.BlockOffer, on day: PlanningDay, planner: DayPlanner, now: Date) throws {
        asking = nil
        let block = try planner.add(
            offer.workspace, at: offer.start, minutes: offer.minutes, on: day.plan.day, now: now,
        )
        item = .block(block.id)
    }

    /// Chooses `block` and moves it by `minutes` on `day` at `now`, later when positive.
    public func move(_ block: TimeBlock, by minutes: Int, on day: PlanningDay, planner: DayPlanner, now: Date) throws {
        item = .block(block.id)
        try planner.move(block, to: block.plannedStart + TimeInterval(minutes * 60), on: day.plan.day, now: now)
    }

    /// Chooses `block` and changes its length by `minutes` on `day` at `now`,
    /// longer when positive.
    public func changeLength(
        of block: TimeBlock,
        by minutes: Int,
        on day: PlanningDay,
        planner: DayPlanner,
        now: Date,
    ) throws {
        item = .block(block.id)
        try planner.changeLength(of: block, to: block.plannedMinutes + minutes, on: day.plan.day, now: now)
    }

    /// Removes `block` and chooses nothing.
    public func remove(_ block: TimeBlock, planner: DayPlanner) throws {
        item = nil
        try planner.remove(block)
    }

    /// Chooses `block`, whose form opens.
    public func open(_ block: TimeBlock) {
        item = .block(block.id)
    }

    /// Chooses nothing and closes the popover, as when another day shows.
    public func clear() {
        item = nil
        asking = nil
        offer = 0
    }

    /// Changes the chosen `block` as `intent` asks: a step earlier or later,
    /// shorter or longer, or removed.
    private func change(
        _ block: TimeBlock,
        as intent: Intent,
        on day: PlanningDay,
        planner: DayPlanner,
        now: Date,
    ) throws {
        switch intent {
        case .moveEarlier, .moveLater:
            let minutes = intent == .moveLater ? DayPlanner.step : -DayPlanner.step
            try move(block, by: minutes, on: day, planner: planner, now: now)
        case .shorter, .longer:
            let minutes = intent == .longer ? DayPlanner.step : -DayPlanner.step
            try changeLength(of: block, by: minutes, on: day, planner: planner, now: now)
        case .remove:
            try remove(block, planner: planner)
        case .previous, .next, .open, .dismiss:
            break
        }
    }

    /// The gap of `day` whose popover is open, or `nil`. A popover whose gap
    /// is gone closed with it.
    private func askedOpening(in day: PlanningDay) -> PlanningDay.Opening? {
        guard let asking else { return nil }
        if let opening = day.openings.first(where: { $0.id == asking }) {
            return opening
        }
        self.asking = nil
        return nil
    }

    /// The keys of the open popover of `opening`: the arrow keys choose a
    /// workspace, Return adds its block, and Escape closes the popover.
    private func press(
        _ intent: Intent,
        offering opening: PlanningDay.Opening,
        on day: PlanningDay,
        planner: DayPlanner,
        now: Date,
    ) throws -> Outcome {
        switch intent {
        case .previous:
            offer = max(offer - 1, 0)
        case .next:
            offer = min(offer + 1, max(opening.offers.count - 1, 0))
        case .open:
            guard opening.offers.indices.contains(offer) else { return .ignored }
            try add(opening.offers[offer], on: day, planner: planner, now: now)
            return .planned
        case .dismiss:
            asking = nil
        case .moveEarlier, .moveLater, .shorter, .longer, .remove:
            return .ignored
        }
        return .chosen
    }
}
