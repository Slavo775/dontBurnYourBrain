import DontBurnCore
import Foundation
import Testing

/// The owner's other tools as this Mac has them, with made-up apps in a
/// folder of its own. No test opens anything.
@MainActor
final class OtherToolsTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "DontBurnTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Puts the app with `identifier` there, or replaces it, as an update does.
    private func put(_ identifier: String, version: String, scheme: String) throws {
        let contents = app(identifier).appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": identifier, "CFBundleShortVersionString": version,
            "CFBundleURLTypes": [["CFBundleURLSchemes": [scheme]]],
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
    }

    private func app(_ identifier: String) -> URL {
        folder.appending(path: "\(identifier).app")
    }

    /// The tools of the apps in the folder.
    private func tools(notInstalled: Set<OtherTool> = []) -> OtherTools {
        OtherTools(notInstalled: notInstalled) { [folder] identifier in
            let app = folder.appending(path: "\(identifier).app")
            return FileManager.default.fileExists(atPath: app.path) ? app : nil
        }
    }

    @Test func `without the other apps there is no tool to offer`() {
        let tools = tools()
        tools.look()
        #expect(tools.here.isEmpty)
    }

    @Test func `the Tasks app answers for insight-flow too`() throws {
        try put(OtherTool.tasks.bundleIdentifier, version: "0.6.0", scheme: "tasks-app")
        let tools = tools()
        #expect(tools.here.isEmpty)
        tools.look()
        #expect(tools.here == [.tasks, .insightFlow])
        try put(OtherTool.sessionLab.bundleIdentifier, version: "0.6.0", scheme: "ai-session-lab")
        tools.look()
        #expect(tools.here == [.tasks, .insightFlow, .sessionLab])
    }

    @Test func `a tool too old to know its address shows after its update`() throws {
        try put(OtherTool.sessionLab.bundleIdentifier, version: "0.5.1", scheme: "ai-session-lab")
        let tools = tools()
        tools.look()
        #expect(tools.here.isEmpty)
        try put(OtherTool.sessionLab.bundleIdentifier, version: "0.6.0", scheme: "ai-session-lab")
        tools.look()
        #expect(tools.here == [.sessionLab])
    }

    @Test func `the timesheet shows from Tasks 0_7_0 on, and leaves with the app`() throws {
        try put(OtherTool.tasks.bundleIdentifier, version: "0.6.9", scheme: "tasks-app")
        let tools = tools()
        tools.look()
        #expect(tools.timesheet == nil && tools.here.contains(.tasks))
        try put(OtherTool.tasks.bundleIdentifier, version: "0.7.0", scheme: "tasks-app")
        tools.look()
        #expect(tools.timesheet == TasksApp.timesheetAddress)
        try FileManager.default.removeItem(at: app(OtherTool.tasks.bundleIdentifier))
        tools.look()
        #expect(tools.timesheet == nil)
    }

    @Test func `a tool that is gone leaves, and pressing it opens nothing`() throws {
        try put(OtherTool.tasks.bundleIdentifier, version: "0.6.0", scheme: "tasks-app")
        let tools = tools()
        var opened = 0
        tools.onOpen = { opened += 1 }
        tools.look()
        try FileManager.default.removeItem(at: app(OtherTool.tasks.bundleIdentifier))
        tools.open(.tasks)
        #expect(tools.here.isEmpty)
        #expect(opened == 0)
    }

    @Test func `a check makes a tool read as not on this Mac`() throws {
        try put(OtherTool.tasks.bundleIdentifier, version: "0.6.0", scheme: "tasks-app")
        try put(OtherTool.sessionLab.bundleIdentifier, version: "0.6.0", scheme: "ai-session-lab")
        let tools = tools(notInstalled: OtherTool.notInstalled(from: OtherTool.tasks.bundleIdentifier))
        tools.look()
        #expect(tools.here == [.sessionLab])
    }

    @Test func `an app with no readable plist is no tool`() throws {
        try FileManager.default.createDirectory(
            at: app(OtherTool.tasks.bundleIdentifier).appending(path: "Contents"), withIntermediateDirectories: true,
        )
        let tools = tools()
        tools.look()
        #expect(tools.here.isEmpty)
        let plist = app(OtherTool.tasks.bundleIdentifier).appending(path: "Contents/Info.plist")
        try Data("no plist".utf8).write(to: plist)
        tools.look()
        #expect(tools.here.isEmpty)
    }
}
