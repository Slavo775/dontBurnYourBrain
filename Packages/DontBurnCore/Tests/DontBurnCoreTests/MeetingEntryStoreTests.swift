@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #129: the meeting an entry was made from survives closing and reopening
// the store. The store lives in a temporary folder that is removed afterwards.

@Test func `the meeting an entry was made from survives closing and reopening the store`() throws {
    try withTemporaryFolder { folder in
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let acme = Workspace(name: "Acme", color: .teal)
            context.insert(acme)
            try context.save()
            let engine = TimerEngine(context: context)
            try engine.start(acme, minutes: 120, rhythm: .none, at: nine)
            try engine.take(meetingEvent(20, 40, key: "event-1"), in: acme.id, at: at(50))
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let made = try entries(context).filter { $0.calendarEventKey != nil }
        #expect(made.map(\.calendarEventKey) == ["event-1"])
        #expect(made.map(\.note) == ["Design review"])
        #expect(made.map(\.source) == [.calendar])
        #expect(try TimerEngine(context: context).isTaken(meetingEvent(60, 80, title: "Moved", key: "event-1")))
    }
}
