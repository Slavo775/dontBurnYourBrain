import Foundation
import SwiftData

/// What ``DayPlanner/makeRoom(for:now:)`` changed for meetings that took
/// time from the plan, kept in memory only and never in the store, so its
/// line can tell of it and ``DayPlanner/undo(_:)`` can put the plan back.
public struct RoomAdjustment {
    /// The meetings that took the time, each from its start to its end, by
    /// start, one per meeting. Their times only, never a title.
    public let meetings: [DateInterval]
    /// Each record of the blocks and breaks they took time from that had not
    /// started, as it was right before.
    let before: [PlanRecord]
    /// Each such record as it was left, the parts made then too.
    let after: [PlanRecord]
    /// The keys of the meetings each record of ``before`` is kept over by an undo, by its identifier.
    let undone: [UUID: Set<String>]

    /// Whether its line shows at `moment`: until the earliest of its meetings starts.
    public func isShown(at moment: Date) -> Bool {
        meetings.first.map { moment < $0.start } ?? false
    }
}

public extension DayPlanner {
    /// Puts the plan back as it was before `adjustment`: each record it
    /// changed gets its time, its state and what it remembered back, each
    /// one it removed comes back with its own identifier and fields, and the
    /// parts it made go. Each record that comes back is kept over the
    /// meetings that took its time, so they never take it again.
    ///
    /// Refused with ``DayPlanError/insertChanged`` when a record it left
    /// changed since, as by a later adjustment or a change by hand, or when
    /// the workspace of a block it removed is gone. Nothing changes when it throws.
    func undo(_ adjustment: RoomAdjustment) throws {
        guard let byID = try unchanged(adjustment) else { throw DayPlanError.insertChanged }
        let left = Set(adjustment.after.map(\.id))
        let comebacks = try adjustment.before.filter { !left.contains($0.id) }.map(comeback)
        let kept = Set(adjustment.before.map(\.id))
        for record in adjustment.after where !kept.contains(record.id) {
            if let block = byID[record.id] {
                context.delete(block)
            }
        }
        var restored: [TimeBlock] = []
        for record in adjustment.before {
            if let block = byID[record.id] {
                record.restore(on: block)
                restored.append(block)
            }
        }
        restored += comebacks.map { $0() }
        for block in restored {
            let keys = roomKeys(block.roomUndoneKeys).union(adjustment.undone[block.id] ?? [])
            block.roomUndoneKeys = roomText(keys)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Whether ``undo(_:)`` finds what `adjustment` left as it left it, so
    /// it may put it back, as long as no workspace it needs is gone.
    func canUndo(_ adjustment: RoomAdjustment) throws -> Bool {
        try unchanged(adjustment) != nil
    }

    /// The stored records of `adjustment` by identifier when what it left
    /// is as it left it, and no record it removed is back, or `nil`.
    private func unchanged(_ adjustment: RoomAdjustment) throws -> [UUID: TimeBlock]? {
        let ids = (adjustment.before + adjustment.after).map(\.id)
        let stored = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { ids.contains($0.id) }))
        let byID = Dictionary(stored.map { ($0.id, $0) }) { first, _ in first }
        let left = Set(adjustment.after.map(\.id))
        guard adjustment.after.allSatisfy({ byID[$0.id].map(PlanRecord.init) == $0 }),
              adjustment.before.allSatisfy({ left.contains($0.id) || byID[$0.id] == nil })
        else { return nil }
        return byID
    }

    /// Makes every part of the block `block` is a part of forget it, unsaved,
    /// as after he changed a part by hand, so nothing joins back later. A
    /// part hidden while meetings took all of its time goes, since it can
    /// no longer come back.
    internal func forgetRoom(of block: TimeBlock) throws {
        guard let original = block.roomOriginalID else { return }
        let id: UUID? = original
        for part in try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.roomOriginalID == id })) {
            if part.isHidden {
                context.delete(part)
            } else {
                part.forgetRoom()
            }
        }
    }
}

extension TimeBlock {
    /// Whether meetings hid it, see ``TimeBlockState/hidden``.
    var isHidden: Bool {
        stateRaw == TimeBlockState.hidden.rawValue
    }

    /// Forgets the original it is a part of, keeping the meetings he undid its room for.
    func forgetRoom() {
        roomOriginalID = nil
        roomOriginalStart = nil
        roomOriginalMinutes = nil
        roomMeetingKeys = nil
    }
}

/// The keys `text` holds, one per line.
func roomKeys(_ text: String?) -> Set<String> {
    Set((text ?? "").split(separator: "\n").map(String.init))
}

/// `keys` one per line, sorted, or `nil` for none.
func roomText(_ keys: Set<String>) -> String? {
    keys.isEmpty ? nil : keys.sorted().joined(separator: "\n")
}
