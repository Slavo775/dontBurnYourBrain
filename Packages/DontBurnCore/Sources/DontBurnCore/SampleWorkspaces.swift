#if DEBUG
import Foundation
import SwiftData

/// More workspaces for the sample data with `-DontBurnSampleWorkspaces
/// <count>`, after Acme, Globex and Personal, so the panel can be seen with
/// a long list.
///
/// The value comes from a launch argument, which is input from outside the
/// app, so its size and shape are checked before it is read.
public enum SampleWorkspaces {
    /// Neutral made-up names for the workspaces after Acme, Globex and
    /// Personal, in order.
    static let names = ["Errands", "Garden", "Music", "Writing", "Cooking", "Travel", "Fitness", "Photos", "Home"]
    /// The counts it takes: the three sample workspaces, up to three past
    /// the nine that have a number key.
    static let range = 3 ... 3 + names.count

    /// The count `raw` names, or `nil` unless it is ASCII digits alone,
    /// within ``range``.
    public static func count(from raw: String) -> Int? {
        wholeNumber(from: raw, in: range)
    }

    /// Adds workspaces after Acme, Globex and Personal to the sample set in
    /// `context` until it has `count`, and saves: each named from ``names``,
    /// in the colors in turn, with the default length, no project and no
    /// hours of its own. A `count` of three or less adds none.
    public static func seed(upTo count: Int, into context: ModelContext) throws {
        let colors = WorkspaceColor.allCases
        for (offset, name) in names.prefix(max(0, count - 3)).enumerated() {
            let position = offset + 3
            context.insert(Workspace(name: name, color: colors[position % colors.count], sortOrder: position))
        }
        try context.save()
    }
}
#endif
