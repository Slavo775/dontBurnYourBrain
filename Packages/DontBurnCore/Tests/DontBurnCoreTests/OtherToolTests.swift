@testable import DontBurnCore
import Foundation
import Testing

/// The owner's other tools: their addresses, and which app answers them.
struct OtherToolTests {
    private let session = "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0"

    @Test func `each tool has an address of its own, and the app that answers it`() {
        #expect(OtherTool.allCases.map { $0.address?.absoluteString } == [
            "tasks-app://open", "tasks-app://insight-flow", "ai-session-lab://open",
        ])
        #expect(OtherTool.tasks.bundleIdentifier == TasksApp.bundleIdentifier)
        #expect(OtherTool.insightFlow.bundleIdentifier == TasksApp.bundleIdentifier)
        #expect(OtherTool.allCases.map(\.name) == ["Tasks", "insight-flow", "AI Session Lab"])
    }

    @Test func `a session opens in AI Session Lab, and its project in the other two`() {
        let folder = "/Volumes/code/acme web_2.0"
        #expect(OtherTool.allCases.map { $0.address(ofSession: session, in: folder)?.absoluteString } == [
            "tasks-app://project/-Volumes-code-acme-web-2-0",
            "tasks-app://insight-flow/-Volumes-code-acme-web-2-0",
            "ai-session-lab://\(session)",
        ])
    }

    @Test func `a folder is written as Claude Code writes it, one hyphen for each UTF-16 unit it does not keep`() {
        #expect(OtherTool.tasks.address(ofSession: session, in: "/a/č/٣/🙂x")?.absoluteString
            == "tasks-app://project/-a-------x")
        #expect(OtherTool.tasks.address(ofSession: session, in: "/a/?b#c%20/../d")?.absoluteString
            == "tasks-app://project/-a--b-c-20----d")
    }

    @Test(arguments: ["", "/", "code/acme", "-code"])
    func `a session without a folder has no project to open`(folder: String) {
        #expect(OtherTool.tasks.address(ofSession: session, in: folder) == nil)
        #expect(OtherTool.insightFlow.address(ofSession: session, in: folder) == nil)
        #expect(OtherTool.sessionLab.address(ofSession: session, in: folder) != nil)
    }

    @Test func `a folder's name is at most as long as the tools take it`() {
        let longest = "/" + String(repeating: "a", count: OtherTool.folderLimit - 1)
        #expect(OtherTool.tasks.address(ofSession: session, in: longest) != nil)
        #expect(OtherTool.tasks.address(ofSession: session, in: longest + "a") == nil)
    }

    @Test(arguments: ["", "short", "open/../x", "a b c d e", String(repeating: "a", count: 65)])
    func `only a session's id makes an address`(id: String) {
        #expect(OtherTool.sessionLab.address(ofSession: id, in: "/Volumes/code") == nil)
    }

    @Test func `an app answers when it is the tool's own, new enough, and has its scheme`() {
        func info(
            _ version: String?, _ schemes: [String], identifier: String = TasksApp.bundleIdentifier,
        ) -> [String: Any] {
            var info: [String: Any] = [
                "CFBundleIdentifier": identifier, "CFBundleURLTypes": [["CFBundleURLSchemes": schemes]],
            ]
            info["CFBundleShortVersionString"] = version
            return info
        }
        #expect(OtherTool.tasks.isAnswered(by: info("0.6.0", ["tasks-app"])))
        #expect(OtherTool.insightFlow.isAnswered(by: info("0.10.0", ["other", "tasks-app"])))
        #expect(OtherTool.sessionLab.isAnswered(
            by: info("1.0", ["ai-session-lab"], identifier: OtherTool.sessionLab.bundleIdentifier),
        ))
        #expect(!OtherTool.tasks.isAnswered(by: info("0.5.9", ["tasks-app"])))
        #expect(!OtherTool.tasks.isAnswered(by: info(nil, ["tasks-app"])))
        #expect(!OtherTool.tasks.isAnswered(by: info("0.6.0", ["other"])))
        #expect(!OtherTool.tasks.isAnswered(by: info("0.6.0", ["tasks-app"], identifier: "com.example.tasks")))
        #expect(!OtherTool.sessionLab.isAnswered(by: info("0.6.0", ["ai-session-lab"])))
        #expect(!OtherTool.tasks.isAnswered(by: [:]))
        // The timesheet came later, with an address of its own.
        #expect(TasksApp.timesheetAddress?.absoluteString == "tasks-app://timesheet")
        #expect(!OtherTool.tasks.isAnswered(by: info("0.6.9", ["tasks-app"]), since: TasksApp.timesheetVersion))
        #expect(OtherTool.tasks.isAnswered(by: info("0.7.0", ["tasks-app"]), since: TasksApp.timesheetVersion))
    }

    @Test func `a check can make a tool read as not on this Mac`() {
        let tasks = TasksApp.bundleIdentifier
        #expect(OtherTool.notInstalled(from: "com.apple.Terminal,\(tasks)") == [.tasks, .insightFlow])
        #expect(OtherTool.notInstalled(from: OtherTool.sessionLab.bundleIdentifier) == [.sessionLab])
        #expect(OtherTool.notInstalled(from: "").isEmpty)
        #expect(OtherTool.notInstalled(from: String(repeating: ",", count: 128 - tasks.utf8.count) + tasks).count == 2)
        #expect(OtherTool.notInstalled(from: String(repeating: ",", count: 129 - tasks.utf8.count) + tasks).isEmpty)
    }
}
