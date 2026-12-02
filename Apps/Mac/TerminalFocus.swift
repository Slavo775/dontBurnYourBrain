import AppKit
import CoreServices
import DontBurnCore
import Observation
import os

/// Brings a session's own tab forward in the terminal that holds it, or its
/// window in an editor. One adapter per terminal and per editor.
protocol TerminalFocusing: Sendable {
    /// The terminal or editor it brings forward.
    var terminal: TerminalApp { get }

    /// Brings `session`'s tab or window forward. For a terminal, macOS asks
    /// the user for Automation first when it has not asked for it yet. Sends
    /// nothing for a tab that is gone, nor to an editor that is not running.
    func focus(_ session: AgentSession) async -> FocusOutcome
}

/// iTerm2: the session by the unique ID the hook reported. A UUID is never
/// given to another session, so it needs no other check.
struct ITerm2Focus: TerminalFocusing {
    let terminal = TerminalApp.iTerm2

    func focus(_ session: AgentSession) async -> FocusOutcome {
        guard case let .iTerm2(sessionID)? = session.focusHandle else { return .gone }
        if let refusal = await AppleEvents.askToControl(terminal) {
            return refusal
        }
        return await AppleEvents.call(Self.script, handler: "focussession", with: sessionID)
    }

    /// Selects the window, the tab and the session, un-minimizing the window
    /// when needed, and activates iTerm2. Reads only the unique ID of other
    /// sessions. Answers whether it found the session.
    private static let script = """
    on focussession(target)
        if application id "com.googlecode.iterm2" is not running then return false
        tell application id "com.googlecode.iterm2"
            with timeout of 5 seconds
                repeat with winId in (get id of windows)
                    set idsPerTab to unique ID of sessions of tabs of window id winId
                    repeat with t from 1 to count of idsPerTab
                        set ids to item t of idsPerTab
                        repeat with s from 1 to count of ids
                            if item s of ids is target then
                                set w to window id winId
                                if miniaturized of w then set miniaturized of w to false
                                select w
                                select tab t of w
                                select session s of tab t of w
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end repeat
            end timeout
        end tell
        return false
    end focussession
    """
}

/// Terminal: the tab by its tty, and only while the session's `claude`
/// process still holds that tty, because a closed tab's tty goes to the next
/// tab at once.
///
/// Each step that reaches the system is passed in, so a test decides each one
/// and nothing is sent, read or waited for. The defaults are the real ones.
struct TerminalTabFocus: TerminalFocusing {
    let terminal = TerminalApp.terminal

    /// `nil` when the app may control Terminal, asking the user first, otherwise why nothing is sent.
    var askToControl: @Sendable (TerminalApp) async -> FocusOutcome? = AppleEvents.askToControl

    /// Runs the script for the tab of a device path such as `/dev/ttys004`.
    var focusTab: @Sendable (String) async -> FocusOutcome = { device in
        await AppleEvents.call(TerminalTabFocus.script, handler: "focustty", with: device)
    }

    /// The tty a process holds, if any.
    var ttyOfProcess: @Sendable (Int32) -> String? = TerminalDevice.name(ofProcess:)

    /// Starts listening for a Space change, and returns the wait for one.
    var watchSpaceChange: @Sendable () -> @Sendable () async -> Bool = TerminalTabFocus.watchSpaceChange

    func focus(_ session: AgentSession) async -> FocusOutcome {
        guard case let .terminal(tty)? = session.focusHandle, session.stillHoldsTTY(lookingUp: ttyOfProcess) else {
            return .gone
        }
        if let refusal = await askToControl(terminal) {
            return refusal
        }
        // Again, since the user may have taken a while over the prompt.
        guard session.stillHoldsTTY(lookingUp: ttyOfProcess) else { return .gone }
        let spaceChange = watchSpaceChange()
        let outcome = await focusTab("/dev/" + tty)
        // Activating Terminal brings forward the window that was in front when
        // it was last active. When that window is on another Space, such as
        // another window's full screen, macOS moves there. Once that move ends,
        // bringing the tab's window forward again moves on to the tab's own
        // Space, so the screen jumps twice. Before the move ends, it does nothing.
        guard outcome == .focused, await spaceChange() else {
            return outcome
        }
        guard session.stillHoldsTTY(lookingUp: ttyOfProcess) else { return .gone }
        return await focusTab("/dev/" + tty)
    }

    /// How long macOS may take to move to another Space after Terminal is
    /// activated. The move ended 0.25 s after the script answered when measured.
    private static let spaceMoveLength = Duration.seconds(1)

    /// Starts listening for a Space change. The wait it returns answers
    /// whether one came since, or comes before ``spaceMoveLength`` ends.
    private static func watchSpaceChange() -> @Sendable () async -> Bool {
        let posts = NSWorkspace.shared.notificationCenter.notifications(
            named: NSWorkspace.activeSpaceDidChangeNotification,
        )
        return { await arrives(posts, within: spaceMoveLength) }
    }

    /// Whether one of `posts` arrives before `limit` ends. It counts those
    /// posted since `posts` was made.
    private static func arrives(_ posts: NotificationCenter.Notifications, within limit: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await posts.first { _ in true } != nil }
            group.addTask {
                // Cancelled when a post came first, and then not read.
                try? await Task.sleep(for: limit)
                return false
            }
            let arrived = await group.next() ?? false
            group.cancelAll()
            return arrived
        }
    }

    /// Selects the tab, brings its window to the front, un-minimizing it when
    /// needed, and activates Terminal. Each tab is a window of its own in
    /// Terminal's AppleScript. Reads only the tty of other tabs. Answers
    /// whether it found the tab.
    private static let script = """
    on focustty(target)
        if application id "com.apple.Terminal" is not running then return false
        tell application id "com.apple.Terminal"
            with timeout of 5 seconds
                repeat with winId in (get id of windows)
                    set ttys to tty of tabs of window id winId
                    repeat with i from 1 to count of ttys
                        if item i of ttys is target then
                            set w to window id winId
                            if miniaturized of w then set miniaturized of w to false
                            set selected of tab i of w to true
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end timeout
        end tell
        return false
    end focustty
    """
}

/// VS Code or Cursor, which have no AppleScript and name no tab: the window
/// that has exactly the session's folder open when the app is sure of the
/// folder, and otherwise the editor alone. No Apple event, so no permission.
/// An editor that is not running is sent nothing, so it is never started.
struct EditorWindowFocus: TerminalFocusing {
    let terminal: TerminalApp
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "focus")

    func focus(_ session: AgentSession) async -> FocusOutcome {
        guard session.focusHandle == .editor(terminal) else { return .notSent }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: terminal.rawValue)
        guard let editor = running.first else { return .notRunning }
        guard let folder = session.editorFolder(isDirectory: FolderPath.isDirectory) else {
            log.info("Focus in \(terminal.name, privacy: .public) brings the editor forward only")
            return await Self.bringForward(editor)
        }
        log.info("Focus in \(terminal.name, privacy: .public) opens the session's folder")
        guard let app = editor.bundleURL else { return .failed(0) }
        // What `open -b <bundle id> <folder>` does, the command the spike
        // measured: LaunchServices hands the folder to the running editor,
        // which focuses the window that has it open. With the running copy's
        // own bundle, so no other copy is picked.
        // ponytail: an editor that quits between the check above and this
        // open, a few milliseconds, is started again by LaunchServices.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        do {
            let url = URL(filePath: folder, directoryHint: .isDirectory)
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
            return .focused
        } catch {
            return .failed((error as NSError).code)
        }
    }

    /// Activates `editor` with its own front window, by the process alone.
    /// Never through `open -b` without a folder, `openApplication` or an
    /// AppleScript `activate`: each can send a reopen event, which VS Code
    /// answers with a new window when none of its windows shows.
    @MainActor
    private static func bringForward(_ editor: NSRunningApplication) -> FocusOutcome {
        // Hands the active state over when this app has it, as Apple's
        // cooperative activation asks. The panel does not make the app active,
        // so the request then rests on the press that just reached the app.
        NSApp.yieldActivation(to: editor)
        return editor.activate() ? .focused : .failed(0)
    }
}

/// The Apple events the adapters send. Each can block, so each runs off the main actor.
enum AppleEvents {
    // AppleScript's codes for calling a handler, from Carbon's ASRegistry.h,
    // which is not worth importing Carbon for: 'ascr', 'psbr' and 'snam'.
    private static let appleScriptSuite: AEEventClass = 0x6173_6372
    private static let subroutineEvent: AEEventID = 0x7073_6272
    private static let subroutineName: AEKeyword = 0x736E_616D

    /// Whether macOS lets the app control `terminal`. With `asking`, macOS
    /// asks the user when it has no answer yet, and this waits for it.
    @concurrent
    nonisolated static func permission(for terminal: TerminalApp, asking: Bool) async -> AutomationPermission {
        AutomationPermission(status: status(for: terminal, asking: asking))
    }

    /// `nil` when the app may control `terminal`, asking the user first when
    /// macOS has not asked yet, otherwise why nothing is sent.
    @concurrent
    nonisolated static func askToControl(_ terminal: TerminalApp) async -> FocusOutcome? {
        let status = status(for: terminal, asking: true)
        switch AutomationPermission(status: status) {
        case .allowed: return nil
        case .denied: return .denied
        case .notRunning, .notInstalled: return .gone
        case .notAsked, .unknown: return .failed(Int(status))
        }
    }

    /// Blocks while macOS asks the user, and answers `procNotFound` for a terminal that is not running.
    private nonisolated static func status(for terminal: TerminalApp, asking: Bool) -> Int32 {
        let target = NSAppleEventDescriptor(bundleIdentifier: terminal.rawValue)
        return withExtendedLifetime(target) {
            guard let address = target.aeDesc else { return -600 }
            return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, asking)
        }
    }

    /// Whether the screen is locked now. On an unlocked screen the key is missing.
    nonisolated static var isScreenLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    /// Calls `handler` in `source` with `argument`, which goes in as an Apple
    /// event parameter, never into the script's text.
    @concurrent
    nonisolated static func call(_ source: String, handler: String, with argument: String) async -> FocusOutcome {
        guard let script = NSAppleScript(source: source) else { return .failed(0) }
        let call = NSAppleEventDescriptor(
            eventClass: appleScriptSuite,
            eventID: subroutineEvent,
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID),
        )
        // AppleScript keeps a handler's name in lowercase.
        call.setParam(NSAppleEventDescriptor(string: handler.lowercased()), forKeyword: subroutineName)
        let arguments = NSAppleEventDescriptor.list()
        arguments.insert(NSAppleEventDescriptor(string: argument), at: 0)
        call.setParam(arguments, forKeyword: AEKeyword(keyDirectObject))
        var error: NSDictionary?
        let result = script.executeAppleEvent(call, error: &error)
        let number = (error?[NSAppleScript.errorNumber] as? NSNumber)?.intValue
        // A script that failed to compile names no number.
        return FocusOutcome(found: result.booleanValue, errorNumber: error == nil ? nil : number ?? 0)
    }
}

/// Brings sessions' tabs and editor windows forward, knows which terminals
/// are installed and macOS lets the app control, and which editors are
/// installed and running.
///
/// It asks macOS for Automation only when Focus is pressed, once per
/// terminal, and reads the answer without asking when the sessions or
/// Settings show. The editors need no permission. With the sample data it
/// sends no Apple event and reads nothing: every terminal reads as allowed,
/// both editors as installed and running, and Focus does nothing.
@MainActor
@Observable
final class TerminalFocus {
    /// The terminals that need Automation, in the order Settings lists them.
    static let terminals: [TerminalApp] = [.iTerm2, .terminal]
    /// The editors, in the order Settings lists them, after the terminals.
    static let editors: [TerminalApp] = [.visualStudioCode, .cursor]

    /// Each terminal's permission as last read, or that it is not installed.
    private(set) var permissions: [TerminalApp: AutomationPermission] = [:]
    /// Whether each installed editor runs, as last read. An editor that is
    /// not installed is left out.
    private(set) var installedEditors: [TerminalApp: Bool] = [:]

    private let adapters: [TerminalApp: any TerminalFocusing]
    private let isSample: Bool
    private let isInstalled: (TerminalApp) -> Bool
    /// Reads a terminal's permission without asking the user.
    private let readPermission: @Sendable (TerminalApp) async -> AutomationPermission
    private let isScreenLocked: () -> Bool
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "focus")

    /// `adapters`, `isInstalled`, `readPermission` and `isScreenLocked` reach
    /// the system, so a test passes fakes. The defaults are the real ones.
    /// `notInstalled` names the apps that read as not installed whatever the
    /// Mac has, with the sample data too: the stand-in `-DontBurnNotInstalled`.
    init(
        isSample: Bool,
        notInstalled: Set<TerminalApp> = [],
        adapters: [any TerminalFocusing] = [ITerm2Focus(), TerminalTabFocus()]
            + TerminalFocus.editors.map { EditorWindowFocus(terminal: $0) },
        isInstalled: @escaping (TerminalApp) -> Bool = { app in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.rawValue) != nil
        },
        readPermission: @escaping @Sendable (TerminalApp) async -> AutomationPermission = { terminal in
            await AppleEvents.permission(for: terminal, asking: false)
        },
        isScreenLocked: @escaping () -> Bool = { AppleEvents.isScreenLocked },
    ) {
        self.isSample = isSample
        // The sample data reads nothing, so there every app is installed but the stand-in's.
        self.isInstalled = { app in !notInstalled.contains(app) && (isSample || isInstalled(app)) }
        self.readPermission = readPermission
        self.isScreenLocked = isScreenLocked
        self.adapters = Dictionary(uniqueKeysWithValues: adapters.map { ($0.terminal, $0) })
        if isSample {
            permissions = Dictionary(uniqueKeysWithValues: Self.terminals.map { terminal in
                (terminal, self.isInstalled(terminal) ? .allowed : .notInstalled)
            })
            installedEditors = Dictionary(
                uniqueKeysWithValues: Self.editors.filter(self.isInstalled).map { ($0, true) },
            )
        }
    }

    /// Reads again which editors are installed and which of them run.
    func readEditors() {
        guard !isSample else { return }
        installedEditors = Dictionary(uniqueKeysWithValues: Self.editors.filter(isInstalled).map { editor in
            (editor, !NSRunningApplication.runningApplications(withBundleIdentifier: editor.rawValue).isEmpty)
        })
    }

    /// The terminals macOS refused the app, whose sessions get no Focus button.
    var denied: Set<TerminalApp> {
        Set(permissions.compactMap { $0.value == .denied ? $0.key : nil })
    }

    /// `terminal`'s permission as last read.
    func permission(of terminal: TerminalApp) -> AutomationPermission {
        permissions[terminal] ?? .unknown
    }

    /// Reads each terminal's permission again, without asking the user, or that
    /// it is not installed, which macOS would answer as not running.
    func readPermissions() async {
        guard !isSample else { return }
        for terminal in Self.terminals {
            permissions[terminal] = isInstalled(terminal) ? await readPermission(terminal) : .notInstalled
        }
    }

    /// Brings `session`'s tab or editor window forward. Nothing is sent while the screen is locked.
    func focus(_ session: AgentSession) async -> FocusOutcome {
        guard let terminal = session.focusHandle?.terminal, let adapter = adapters[terminal] else { return .notSent }
        guard !isSample else {
            log.info("Focus with the sample data sends nothing")
            return .notSent
        }
        // While it is locked, activating a terminal blocks for about 2 s and brings nothing forward.
        guard !isScreenLocked() else {
            log.info("Focus while the screen is locked sends nothing")
            return .notSent
        }
        let outcome = await adapter.focus(session)
        switch outcome {
        case .focused: permissions[terminal] = .allowed
        case .denied: permissions[terminal] = .denied
        case .gone, .timedOut, .notRunning, .notSent, .failed: break
        }
        log.info("Focus in \(terminal.name, privacy: .public): \(String(describing: outcome), privacy: .public)")
        return outcome
    }
}
