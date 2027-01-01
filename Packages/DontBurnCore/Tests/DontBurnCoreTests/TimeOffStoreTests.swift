@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: time off survives closing and reopening the store with no Out of
// office title in it. The store lives in a temporary folder that is removed
// afterwards.

@Test func `time off survives closing and reopening the store, and no Out of office title is ever in it`() throws {
    let title = "OOO: Acme dentist"
    try withTemporaryFolder { folder in
        var acmeID = UUID()
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let acme = Workspace(name: "Acme", color: .teal)
            context.insert(acme)
            try context.save()
            acmeID = acme.id
            let planner = TimeOffPlanner(context: context)
            try planner.takeDayOff(monday(12), in: prague, for: acme)
            try planner.takeDayOff(local(12, 8, 12), in: prague, for: nil)
            let away = outOfOffice(monday(13), monday(15), title: title, key: "server-ooo")
            let day = MeetingDay(monday(12), in: prague, events: [away], choices: counting((acmeTeam, acme.id)))
            for mark in try TimeOffDay(day, in: context).marks where mark.source == .calendar {
                try planner.markWorkedAnyway(mark)
            }
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let records = try context.fetch(FetchDescriptor<TimeOff>(sortBy: [SortDescriptor(\.start)]))
        #expect(records.map(\.source) == [.manual, .calendar, .manual])
        #expect(records.map(\.workspaceID) == [acmeID, acmeID, nil])
        #expect(records.map(\.calendarEventKey) == [nil, "server-ooo", nil])
        #expect(records.map(\.isWorkedAnyway) == [false, true, false])
        #expect(records.map(\.start) == [monday(0), monday(13), local(12, 8)])
        #expect(records.map(\.end) == [local(12, 8), monday(15), local(12, 9)])

        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix(ModelStore.fileName) }
        #expect(!files.isEmpty)
        for file in files {
            let bytes = try Data(contentsOf: folder.url.appending(path: file))
            #expect(bytes.range(of: Data("dentist".utf8)) == nil, "\(file)")
        }
    }
}
