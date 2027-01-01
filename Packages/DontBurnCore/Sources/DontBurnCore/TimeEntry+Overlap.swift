import Foundation
import SwiftData

extension TimeEntry {
    /// The entries that lie at least partly between `start` and `end`, the
    /// earliest first. One that only touches either end is left out, and one
    /// still running has no end, so it reaches every time after its start.
    static func overlapping(from start: Date, to end: Date) -> FetchDescriptor<TimeEntry> {
        FetchDescriptor(
            predicate: #Predicate { entry in
                if let entryEnd = entry.end {
                    entry.start < end && entryEnd > start
                } else {
                    entry.start < end
                }
            },
            sortBy: [SortDescriptor(\.start)],
        )
    }
}
