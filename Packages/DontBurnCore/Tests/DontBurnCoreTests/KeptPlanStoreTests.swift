@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #135: a block started from the plan keeps its plan, also in a store
// 0.5.0 wrote and this version moved on.

@Test func `a block started from the plan in a migrated store keeps its plan after reopening`() throws {
    let now = local(12, 7, 14)
    try withTemporaryFolder { folder in
        try writeSample050Store(in: folder.url, now: now)
        let plan: DateInterval
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let planned = try #require(try blocks(context).first { $0.state == .planned && $0.plannedStart > now })
            plan = planned.plannedInterval
            try TimerEngine(context: context).start(planned: planned, at: plan.start.addingTimeInterval(600))
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let kept = try blocks(context).filter { $0.keptPlannedStart != nil }
        #expect(kept.count == 1)
        #expect(kept.first?.keptPlan == plan)
        #expect(kept.first?.plannedStart == plan.start.addingTimeInterval(600))
        #expect(kept.first?.state == .running)
    }
}
