import Foundation
import SwiftData

// Version 9 plus the breaks planned on the day plan. The models of version 9
// are listed here as they are, unchanged, so a version 9 store opens with its
// plan intact. Card #146's version 10, which adds fields to the workspace,
// merges first and then sits between the two: this version then lists its
// models in place of version 9's. The sync rules of version 1 hold here too,
// and every name here is permanent once sync goes live.

/// The eleventh version of the data model.
public enum SchemaV11: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(11, 0, 0)

    /// Every model of this version: those of version 9 and ``PlannedBreak``.
    public static var models: [any PersistentModel.Type] {
        SchemaV9.models + [PlannedBreak.self]
    }

    /// A break planned on the day plan, such as lunch: its time, an optional
    /// name, and whether it was started.
    ///
    /// Not a ``SchemaV9/TimeBlock``, so nothing that counts planned blocks,
    /// such as a workspace's plan, History's plan against what happened or
    /// the time review, ever counts it as work. It names no workspace. Its
    /// name is a note: never sent to a tracker and never written to a log.
    /// Starting it starts a break with nothing running, ``IdleBreak``, which
    /// is never stored as time, and marks it started, so it is not offered
    /// again. Two devices that both start it before they sync each run their
    /// own break and both mark it, which counts nothing twice. Change it
    /// through ``DayPlanner``.
    @Model
    public final class PlannedBreak {
        /// The record's own identifier, kept across devices.
        public var id = UUID()
        /// When it is planned to start, as an absolute instant.
        public internal(set) var plannedStart = SchemaV1.unsetDate
        /// How long it is planned for, in minutes.
        public internal(set) var plannedMinutes = 0
        /// The name he gave it, such as "Lunch", or empty for none.
        public internal(set) var name = ""
        /// When it was started, or `nil` while it never was.
        public internal(set) var startedAt: Date?

        /// A break planned from `plannedStart` for `plannedMinutes`, named `name`.
        init(plannedStart: Date, plannedMinutes: Int, name: String = "") {
            self.plannedStart = plannedStart
            self.plannedMinutes = plannedMinutes
            self.name = name
        }
    }
}

/// A break planned on the day plan. See ``SchemaV11/PlannedBreak``.
public typealias PlannedBreak = SchemaV11.PlannedBreak
