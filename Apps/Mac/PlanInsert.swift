import DontBurnCore
import SwiftUI

// What the form of a new item says when the item lies over planned blocks,
// which it splits, shortens or replaces, see ``DayPlanner/insert(_:on:now:)``.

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
