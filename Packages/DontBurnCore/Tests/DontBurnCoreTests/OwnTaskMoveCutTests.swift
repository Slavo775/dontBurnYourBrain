@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #279: a move that is cut off anywhere goes on where it stopped, and
// no task and no hour is there twice, or missing.

/// Over 160 moves cut off and done again, about 20 s alone and twice that beside all other tests, so the limit is
/// far above both. It only ends a move that hangs.
@MainActor
@Test(.timeLimit(.minutes(5)), arguments: [false, true], [false, true])
func `cut off at any call, before it or after it, a move ends as a whole one does`(
    isLost: Bool, hasFile: Bool,
) async throws {
    let desk = { () throws -> MoveDesk in
        let desk = try MoveDesk()
        if hasFile {
            // Two own tasks were one task in it, by their ticket, and one of them is done.
            try desk.add("Look at the retries", reference: "GLX-101", note: "Look.", from: 200, minutes: 25)
            try OwnTaskRoster(context: desk.desk.context).mark(desk.retry, as: .done)
            desk.bringFileOfHours()
        }
        // Another project's task has the schema's ticket, so that gets its link in a second call.
        desk.app.change {
            $0.tasks.append(StandInTask(id: "T-9", title: "Old", links: ["https://example.com/tickets/42"]))
        }
        return desk
    }
    let texts = { (desk: MoveDesk) in desk.app.change { Set($0.tasks.map(\.brief)) } }
    let whole = try desk()
    await whole.moveAll()
    let expected = whole.there()
    let before = whole.entries()

    var cuts = 0
    for call in 1 ... 500 {
        let desk = try desk()
        let program = CutTasksApp(desk.app, atCall: call, isLost: isLost)
        let move = desk.move(through: program)
        await move.count(at: at(600))
        await move.move { at(600) }
        if program.isWhole {
            #expect(move.outcome == "0 failed, [] wait")
            break
        }
        cuts += 1
        #expect(move.outcome == nil, "call \(call)")

        let again = await desk.moveAll()
        #expect(again.outcome == "0 failed, [] wait", "call \(call)")
        #expect(desk.there() == expected, "call \(call)")
        #expect(texts(desk) == texts(whole), "call \(call)")
        #expect(desk.entries() == before, "call \(call)")
        #expect(!desk.project.usesOwnTasks)
        try desk.expectNothingWaits()
    }
    // Four tasks counted and taken, five days of a task sent, each after a look.
    #expect(cuts > 20)
}

@MainActor
@Test func `stopped by him, it says so and goes on later`() async throws {
    let desk = try MoveDesk()
    let move = desk.move()
    await move.count(at: at(600))
    // The time it asks for before the second task.
    var asked = 0
    await move.move {
        asked += 1
        if asked == 3 {
            move.stop()
        }
        return at(600)
    }
    #expect(move.error is CancellationError)
    #expect(desk.project.usesOwnTasks)
    #expect(desk.there().count < 4)

    let again = await desk.moveAll()
    #expect(again.outcome == "0 failed, [] wait")
    #expect(desk.there().count == 4)
}

@MainActor
@Test func `an app that is gone moves nothing and says why`() async throws {
    let desk = try MoveDesk()
    desk.app.change { $0.isAllowed = false }
    let move = desk.move()
    await move.count(at: at(600))
    #expect(move.error as? TasksAppError == .disconnected)
    await move.move { at(600) }
    #expect(move.error as? TasksAppError == .disconnected)
    #expect(desk.project.trackerAccount == nil)
}
