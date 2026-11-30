@testable import DontBurnCore
import Foundation
import Testing

private let visualStudioCodeApp = "com.microsoft.VSCode"
private let cursorApp = "com.todesktop.230313mzl4w4u92"

/// The Acme session in `editor`, run by `claude` process 30002 in `folder`,
/// whose first event the app saw was `firstEvent`.
private func session(
    _ firstEvent: String = "SessionStart",
    in folder: String = "/code/acme-web",
    editor: String = visualStudioCodeApp,
) throws -> AgentSession {
    var replay = SessionReplay()
    try replay.send(0, firstEvent, ["cwd": folder, "env": ["__CFBundleIdentifier": editor]])
    return try #require(replay.session())
}

/// The one session a `Sessions.json` holding a VS Code session in `folder`
/// decodes as, with `fromSessionStart` as its flag, or without the key when it is `nil`.
private func saved(_ folder: String, fromSessionStart: Bool?) throws -> AgentSession {
    var fields: [String: Any] = [
        "tool": "claude", "id": "s", "folder": folder, "terminalBundleIdentifier": visualStudioCodeApp,
        "processID": 30002, "state": "working", "lastActivity": 0,
    ]
    fields["folderIsFromSessionStart"] = fromSessionStart
    let data = try JSONSerialization.data(withJSONObject: ["sessions": [fields]])
    return try #require(JSONDecoder().decode(SessionStore.self, from: data).sessions.first)
}

/// `session`'s editor folder, and every path the rule asked about, when each
/// path is a directory exactly when `isDirectory` says so.
private func editorFolder(
    of session: AgentSession,
    isDirectory: @escaping (String) -> Bool = { _ in true },
) -> (folder: String?, asked: [String]) {
    var asked: [String] = []
    let folder = session.editorFolder { path in
        asked.append(path)
        return isDirectory(path)
    }
    return (folder, asked)
}

// MARK: - The folder that is sent

@Test(arguments: [visualStudioCodeApp, cursorApp])
func `a SessionStart folder whose .git is a directory is sent, after one look at that .git alone`(
    editor: String,
) throws {
    let result = try editorFolder(of: session(editor: editor))

    #expect(result.folder == "/code/acme-web")
    #expect(result.asked == ["/code/acme-web/.git"])
}

@Test func `a folder whose .git is not a directory is not sent: a worktree, a submodule, a file or none`() throws {
    let result = try editorFolder(of: session()) { _ in false }

    #expect(result.folder == nil)
    #expect(result.asked == ["/code/acme-web/.git"])
}

@Test func `a subfolder of a repository is not sent, and the rule never looks at a parent's .git`() throws {
    let result = try editorFolder(of: session(in: "/code/acme-web/packages/api")) { $0 == "/code/acme-web/.git" }

    #expect(result.folder == nil)
    #expect(result.asked == ["/code/acme-web/packages/api/.git"])
}

@Test(arguments: [
    "/", "//", "", "code/acme-web", "./code/acme-web", "~/code/acme-web", "/code/acme-web/", "/code//acme-web",
    "//code/acme-web", "/code/./acme-web", "/code/../acme-web", "/./code/acme-web", "/../code/acme-web",
    "/code/acme-web/.", "/code/acme-web/..", "/code/acme\u{0}web", "/code/acme-web\u{0}", "\u{0}/code/acme-web",
])
func `a folder that is not a plain absolute path is never sent, and nothing is looked up for it`(
    folder: String,
) throws {
    let result = try editorFolder(of: session(in: folder))

    #expect(result.folder == nil)
    #expect(result.asked.isEmpty)
}

@Test(arguments: [
    "/a", "/code/acme web", "/code/.acme-web", "/code/..acme-web", "/code/acme-web..", "/code/...", "/code/acme.web",
    "/code/ačme-wéb", "/code/acme-web/.git-like",
])
func `a plain absolute path with dots or spaces inside a part's name is still sent`(folder: String) throws {
    let result = try editorFolder(of: session(in: folder))

    #expect(result.folder == folder)
    #expect(result.asked == [folder + "/.git"])
}

// MARK: - Where the folder came from

@Test(arguments: [
    ("UserPromptSubmit", [:]), ("PermissionRequest", [:]), ("Stop", [:]), ("StopFailure", [:]),
    ("Notification", ["notification_type": "permission_prompt"]),
    ("Notification", ["notification_type": "idle_prompt"]),
    ("SubagentStart", ["agent_id": "agent-a", "agent_type": "general-purpose"]),
    ("SubagentStop", ["agent_id": "agent-a", "agent_type": "general-purpose"]),
] as [(String, [String: String])])
func `a session the app first saw after its SessionStart never has its folder sent`(
    event: String,
    fields: [String: String],
) throws {
    var replay = SessionReplay()
    var all: [String: Any] = fields
    all["env"] = ["__CFBundleIdentifier": visualStudioCodeApp]
    try replay.send(0, event, all)
    let session = try #require(replay.session())

    #expect(session.folderIsFromSessionStart == false)
    #expect(session.focusHandle == .editor(.visualStudioCode))
    #expect(editorFolder(of: session).folder == nil)
    #expect(editorFolder(of: session).asked.isEmpty)
}

@Test(arguments: ["startup", "resume", "clear", "compact"])
func `a session the app first saw by its SessionStart, of any source, has a folder from it`(source: String) throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": source, "env": ["__CFBundleIdentifier": visualStudioCodeApp]])
    let session = try #require(replay.session())

    #expect(session.folderIsFromSessionStart == true)
    #expect(editorFolder(of: session).folder == "/code/acme-web")
}

@Test func `later events of the same claude process keep the folder and where it came from`() throws {
    var replay = SessionReplay()
    let editor: [String: Any] = ["env": ["__CFBundleIdentifier": visualStudioCodeApp]]
    try replay.send(0, "SessionStart", editor)
    try replay.send(1, "UserPromptSubmit", editor.merging(["cwd": "/code/acme-web/packages/api"]) { $1 })
    try replay.send(2, "Stop", editor.merging(["cwd": "/code/globex-data"]) { $1 })

    let session = try #require(replay.session())
    #expect(session.folder == "/code/acme-web")
    #expect(session.folderIsFromSessionStart == true)
    #expect(editorFolder(of: session).folder == "/code/acme-web")
}

@Test func `a later SessionStart of the same claude process does not make a folder seen mid-session sure`() throws {
    var replay = SessionReplay()
    let editor: [String: Any] = ["env": ["__CFBundleIdentifier": visualStudioCodeApp]]
    try replay.send(0, "UserPromptSubmit", editor)
    try replay.send(1, "SessionStart", editor.merging(["source": "compact"]) { $1 })

    let session = try #require(replay.session())
    #expect(session.folderIsFromSessionStart == false)
    #expect(editorFolder(of: session).folder == nil)
}

@Test func `a resume in another process takes its folder again, and is sure of it only from its SessionStart`() throws {
    var replay = SessionReplay()
    let first: [String: Any] = ["env": ["__CFBundleIdentifier": visualStudioCodeApp]]
    try replay.send(0, "UserPromptSubmit", first)
    #expect(replay.session()?.folderIsFromSessionStart == false)

    let resumed: [String: Any] = [
        "source": "resume", "claude_pid": 30003, "cwd": "/code/globex-data",
        "env": ["__CFBundleIdentifier": cursorApp],
    ]
    try replay.send(1, "SessionStart", resumed)
    var session = try #require(replay.session())
    #expect(session.processID == 30003)
    #expect(session.folderIsFromSessionStart == true)
    #expect(session.focusHandle == .editor(.cursor))
    #expect(editorFolder(of: session).folder == "/code/globex-data")

    // A third process the app first saw mid-session, so it missed that process's SessionStart.
    let missed: [String: Any] = ["claude_pid": 30004, "env": ["__CFBundleIdentifier": cursorApp]]
    try replay.send(2, "UserPromptSubmit", missed)
    session = try #require(replay.session())
    #expect(session.processID == 30004)
    #expect(session.folder == "/code/acme-web")
    #expect(session.folderIsFromSessionStart == false)
    #expect(editorFolder(of: session).folder == nil)
}

// MARK: - The saved file

@Test func `a session saved without the key, by an older version, decodes as not from a SessionStart`() throws {
    let session = try saved("/code/acme-web", fromSessionStart: nil)

    #expect(session.folderIsFromSessionStart == nil)
    #expect(session.focusHandle == .editor(.visualStudioCode))
    #expect(editorFolder(of: session).folder == nil)
    #expect(editorFolder(of: session).asked.isEmpty)
}

@Test(arguments: [true, false])
func `a saved flag is read back, and only true lets the folder be sent`(fromSessionStart: Bool) throws {
    let session = try saved("/code/acme-web", fromSessionStart: fromSessionStart)

    #expect(editorFolder(of: session).folder == (fromSessionStart ? "/code/acme-web" : nil))
}

@Test func `a session written to Sessions.json and loaded again keeps where its folder came from`() throws {
    try withTemporaryFolder { temporary in
        var store = SessionStore()
        let environment: [String: Any] = ["env": ["__CFBundleIdentifier": visualStudioCodeApp]]
        try store.apply(HookLine.event("SessionStart", environment), at: HookLine.time(0))
        try store.apply(HookLine.event("UserPromptSubmit", environment, session: HookLine.globex), at: HookLine.time(1))
        try store.save(in: temporary.url)

        let loaded = SessionStore.load(in: temporary.url)

        #expect(loaded == store)
        #expect(loaded.sessions.map(\.folderIsFromSessionStart) == [true, false])
        #expect(loaded.sessions.map { editorFolder(of: $0).folder } == ["/code/acme-web", nil])
    }
}

@Test(arguments: ["\"yes\"", "1", "null", "{}"])
func `a flag of another shape in the file drops the file, as any malformed session does`(value: String) throws {
    try withTemporaryFolder { temporary in
        let session = """
        {"tool":"claude","id":"s","folder":"/code/acme-web","folderIsFromSessionStart":\(value),\
        "terminalBundleIdentifier":"\(visualStudioCodeApp)","processID":30002,"state":"working","lastActivity":0}
        """
        let file = temporary.url.appending(path: SessionStore.fileName)
        try Data(#"{"sessions":[\#(session)]}"#.utf8).write(to: file)

        let sessions = SessionStore.load(in: temporary.url).sessions
        // JSON's null is an absent flag, which counts as false.
        #expect(sessions.map { editorFolder(of: $0).folder } == (value == "null" ? [nil] : []))
    }
}

// MARK: - The .git on the disk

@Test func `only a real directory is a directory: not a file, a symlink to a directory or a missing path`() throws {
    try withTemporaryFolder { temporary in
        let repository = try temporary.make("code/acme-web/.git")
        let worktree = try temporary.make("code/acme-worktree")
        try Data("gitdir: ../acme-web/.git/worktrees/acme-worktree\n".utf8).write(to: URL(filePath: worktree + "/.git"))
        let linked = try temporary.make("code/globex-data")
        try FileManager.default.createSymbolicLink(atPath: linked + "/.git", withDestinationPath: repository)
        let folderLink = temporary.path("code/acme-link")
        let web = temporary.path("code/acme-web")
        try FileManager.default.createSymbolicLink(atPath: folderLink, withDestinationPath: web)

        #expect(FolderPath.isDirectory(repository))
        #expect(FolderPath.isDirectory(web))
        #expect(FolderPath.isDirectory(repository + "/"))
        #expect(!FolderPath.isDirectory(worktree + "/.git"))
        #expect(!FolderPath.isDirectory(linked + "/.git"))
        #expect(!FolderPath.isDirectory(folderLink))
        #expect(!FolderPath.isDirectory(temporary.path("code/reading-notes/.git")))
        #expect(!FolderPath.isDirectory(""))
    }
}

@Test func `on the disk, only the repository's own folder is sent, never its subfolder, a worktree or a link`() throws {
    try withTemporaryFolder { temporary in
        let web = try temporary.make("code/acme-web")
        try temporary.make("code/acme-web/.git")
        let api = try temporary.make("code/acme-web/packages/api")
        let worktree = try temporary.make("code/acme-worktree")
        try Data("gitdir: ../acme-web/.git/worktrees/acme-worktree\n".utf8).write(to: URL(filePath: worktree + "/.git"))
        let linked = try temporary.make("code/globex-data")
        try FileManager.default.createSymbolicLink(atPath: linked + "/.git", withDestinationPath: web + "/.git")
        let plain = try temporary.make("code/reading-notes")

        func sent(_ folder: String) throws -> String? {
            try session(in: folder).editorFolder(isDirectory: FolderPath.isDirectory)
        }

        #expect(try sent(web) == web)
        #expect(try sent(api) == nil)
        #expect(try sent(worktree) == nil)
        #expect(try sent(linked) == nil)
        #expect(try sent(plain) == nil)
        #expect(try sent(temporary.path("code/not-made")) == nil)
    }
}

// MARK: - The handle and the outcome

@Test func `an editor's handle names that editor, and two editors' handles differ`() {
    #expect(FocusHandle.editor(.visualStudioCode).terminal == .visualStudioCode)
    #expect(FocusHandle.editor(.cursor).terminal == .cursor)
    #expect(FocusHandle.editor(.visualStudioCode) != .editor(.cursor))
}

@Test func `an editor session keeps its Focus whatever its folder, tty or tab ID`() throws {
    for folder in ["/code/acme-web", "/code/acme-web/packages/api", "", "code"] {
        #expect(try session(in: folder).focusHandle == .editor(.visualStudioCode))
    }
    var replay = SessionReplay()
    let environment = ["__CFBundleIdentifier": cursorApp]
    try replay.send(0, "SessionStart", ["env": environment], without: ["tty"])
    #expect(replay.session()?.focusHandle == .editor(.cursor))
}

@Test func `no Apple event error is read as the editor not running, which only the editor check reports`() {
    for number in [-600, -609, -1743, -1712, 0, -10004] {
        #expect(FocusOutcome(found: false, errorNumber: number) != .notRunning)
    }
    #expect(FocusOutcome(found: true, errorNumber: nil) != .notRunning)
}
