@testable import DontBurnCore
import Foundation
import Testing

// Card #147: what the agents worked on, and the proposals he closed, live in
// `AgentTime.json` next to the local store and never sync. A file that is
// missing, unreadable or too large gives an empty log and no crash. Each test
// works in a temporary folder that is removed afterwards.

private let projectID = UUID()

/// A log of a cut stretch, an open one with a title and fractions of a
/// second, and a closed proposal.
private func filledLog() -> AgentTimeLog {
    let day = prague.startOfDay(for: nine)
    return agentLog([
        workStretch(projectID, "ACM-412", at(0), at(45), session: "session-a", isCut: true),
        workStretch(
            projectID, "ACM-415", at(50).addingTimeInterval(0.25), at(70).addingTimeInterval(0.75),
            session: "session-b", title: "Order history shows the wrong currency", isOpen: true,
        ),
    ], closed: [ProposalID(day: day, projectID: projectID, issueKey: "ACM-398")])
}

@Test func `a saved log reads back as it was, stretches, cut and open marks, titles and closed proposals`() throws {
    try withTemporaryFolder { folder in
        let log = filledLog()
        try log.save(in: folder.url)

        let loaded = AgentTimeLog.load(in: folder.url)

        #expect(loaded == log)
        #expect(loaded.stretches.map(\.isOpen) == [false, true])
        #expect(loaded.stretches.last?.start == at(50).addingTimeInterval(0.25))
        #expect(FileManager.default.fileExists(atPath: folder.path(AgentTimeLog.fileName)))
    }
}

@Test func `saving makes the folder when it is missing`() throws {
    try withTemporaryFolder { folder in
        let inner = folder.url.appending(path: "store/folder", directoryHint: .isDirectory)
        try filledLog().save(in: inner)

        #expect(AgentTimeLog.load(in: inner) == filledLog())
    }
}

@Test func `a missing file gives an empty log`() throws {
    try withTemporaryFolder { folder in
        #expect(AgentTimeLog.load(in: folder.url) == AgentTimeLog())
        #expect(AgentTimeLog.load(in: folder.url.appending(path: "gone")) == AgentTimeLog())
    }
}

@Test(arguments: [
    Data(), Data("not json".utf8), Data("{\"stretches\": 3}".utf8), Data([0xFF, 0xFE, 0x00, 0x7B]),
    Data("{\"stretches\": [{\"sessionID\": \"a\"}], \"closed\": []}".utf8),
])
func `a file that cannot be read gives an empty log`(contents: Data) throws {
    try withTemporaryFolder { folder in
        try contents.write(to: folder.url.appending(path: AgentTimeLog.fileName))

        #expect(AgentTimeLog.load(in: folder.url) == AgentTimeLog())
    }
}

@Test func `a folder in the file's place gives an empty log`() throws {
    try withTemporaryFolder { folder in
        try folder.make(AgentTimeLog.fileName)

        #expect(AgentTimeLog.load(in: folder.url) == AgentTimeLog())
    }
}

@Test func `a file over 16 MB gives an empty log, one of exactly 16 MB reads`() throws {
    try withTemporaryFolder { folder in
        let url = folder.url.appending(path: AgentTimeLog.fileName)
        let data = try JSONEncoder().encode(filledLog())
        // JSON may end in white space, so the same log fills the file to any size.
        let padding = Data(repeating: 0x20, count: AgentTimeLog.maximumFileSize - data.count)
        try (data + padding).write(to: url)
        #expect(AgentTimeLog.load(in: folder.url) == filledLog())

        try (data + padding + Data(" ".utf8)).write(to: url)
        #expect(AgentTimeLog.load(in: folder.url) == AgentTimeLog())
    }
}

@Test func `saving a log too large for the file drops its oldest stretches, and keeps what he closed`() throws {
    try withTemporaryFolder { folder in
        let title = String(repeating: "Payment page times out on slow networks. ", count: 250)
        let stretches = (0 ..< 2000).map { index in
            workStretch(projectID, "ACM-\(index)", at(Double(index)), at(Double(index) + 1), title: title)
        }
        let log = agentLog(stretches, closed: filledLog().closed)
        #expect(try JSONEncoder().encode(log).count > AgentTimeLog.maximumFileSize)

        try log.save(in: folder.url)

        let size = try #require(
            try FileManager.default.attributesOfItem(atPath: folder.path(AgentTimeLog.fileName))[.size] as? Int,
        )
        #expect(size <= AgentTimeLog.maximumFileSize)
        let loaded = AgentTimeLog.load(in: folder.url)
        #expect(!loaded.stretches.isEmpty)
        #expect(loaded.stretches.count < stretches.count)
        #expect(loaded.stretches == Array(stretches.suffix(loaded.stretches.count)))
        #expect(loaded.closed == log.closed)
    }
}

@Test func `a proposal he dismissed stays dismissed after the log is saved and read again`() throws {
    let desk = try ReviewDesk()
    let day = prague.startOfDay(for: nine)
    var log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(30)),
        workStretch(desk.webShop.id, "ACM-436", at(40), at(60)),
    ])
    log.close(ProposalID(day: day, projectID: desk.webShop.id, issueKey: "ACM-412"))

    try withTemporaryFolder { folder in
        try log.save(in: folder.url)
        let loaded = AgentTimeLog.load(in: folder.url)

        #expect(try proposalLines(desk.proposed(loaded)) == ["15 Web shop ACM-436 20+15=30"])
    }
}

@Test func `a log whose stretches are all fifteen days old is empty once loaded and pruned`() throws {
    try withTemporaryFolder { folder in
        try filledLog().save(in: folder.url)
        var log = AgentTimeLog.load(in: folder.url)
        let fifteenDays = TimeInterval((AgentTimeLog.keepingDays + 1) * 24 * 60 * 60)

        let dropped = log.dropExpired(at: at(70).addingTimeInterval(fifteenDays))
        let droppedAgain = log.dropExpired(at: at(70).addingTimeInterval(fifteenDays))

        #expect(dropped)
        #expect(log == AgentTimeLog())
        #expect(!droppedAgain)
    }
}

@Test func `pruning keeps the stretches and closed proposals still inside their days`() {
    var log = filledLog()

    let dropped = log.dropExpired(at: at(45).addingTimeInterval(TimeInterval(AgentTimeLog.keepingDays * 86400) - 1))

    #expect(!dropped)
    #expect(log == filledLog())
}
