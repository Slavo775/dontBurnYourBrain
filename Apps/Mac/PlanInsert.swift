import DontBurnCore
import SwiftUI

// Putting a new item inside planned blocks, which it splits, shortens or
// replaces, see ``DayPlanner/insert(_:on:now:)``: what its form says, its
// undo, and a planned block's right-click menu.

extension [PlanCut] {
    /// Add, or what Add does to the planned blocks in the way: "Add and
    /// split Acme", "Add and shorten Acme", "Add and replace Acme", or "Add
    /// and change 2 blocks".
    var addTitle: Text {
        guard let cut = first else { return Text("Add") }
        guard count == 1 else { return Text("Add and change \(count) blocks") }
        let name = cut.block.workspace?.name.shownName ?? ""
        return switch cut.effect {
        case .split: Text("Add and split \(name)")
        case .shorten: Text("Add and shorten \(name)")
        case .replace: Text("Add and replace \(name)")
        }
    }
}

/// The sentence that says why an insert was refused, as ``planRefusal(_:)``
/// says it, but for the running block in the way, which is never split, by
/// the name of `running`, its workspace, with what to do instead.
func insertRefusal(_ error: any Error, running: Workspace?) -> String {
    guard case let DayPlanError.inTheWay(.runningBlock(time)) = error, let running else { return planRefusal(error) }
    let name = running.name.shownName, until = timeOfDay(time.end)
    return String(localized: "\(name) is running until \(until). Use Switch to change to another workspace.")
}

extension UndoManager {
    /// Offers ⌘Z, Edit ▸ Undo Insert, for `insertion` when it cut a planned
    /// block, and for nothing else in the app, from the timeline and the
    /// list alike. The undo takes it back through `choice`, the target a
    /// change of day removes, inside `act`, which makes the change and says
    /// why the plan refused it. It offers no redo.
    func registerInsert(
        _ insertion: PlanInsertion, on choice: PlanChoice,
        act: @escaping @MainActor (_ change: (DayPlanner, Date) throws -> Void) -> Void,
    ) {
        guard insertion.changesBlocks else { return }
        registerUndo(withTarget: choice) { choice in
            act { try choice.undo(insertion, planner: $0, now: $1) }
        }
        setActionName(String(localized: "Insert"))
    }
}

/// "Insert here…" in the right-click menu of a planned block that takes a
/// new item inside it. Any other item, a missed block or a break, gets no
/// menu at all, never an empty one.
struct InsertMenu: ViewModifier {
    let block: TimeBlock?
    let insert: (TimeBlock) -> Void

    func body(content: Content) -> some View {
        if let block {
            content.contextMenu {
                Button("Insert here…") { insert(block) }
            }
        } else {
            content
        }
    }
}
