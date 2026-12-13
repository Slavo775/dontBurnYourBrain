import AppKit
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
    /// sessions, and skips a window without an id, which `window id` cannot
    /// name. Takes each id by its index, because inside iTerm2's `tell`,
    /// `contents of` is iTerm2's own term and fails on a plain id. Answers
    /// whether it found the session.
    private static let script = """
    on focussession(target)
        if application id "com.googlecode.iterm2" is not running then return false
        tell application id "com.googlecode.iterm2"
            with timeout of 5 seconds
                set winIds to id of windows
                repeat with i from 1 to count of winIds
                    set winId to item i of winIds
                    if winId is not missing value then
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
                    end if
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

    /// Starts listening for Terminal's own Space change, and returns the wait for one.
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

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "focus")

    /// Starts listening for a Space change, and notes Terminal's processes
    /// and the windows on screen. The wait it returns answers whether one
    /// came since, or comes before ``spaceMoveLength`` ends, and brought a
    /// window of Terminal's on screen that was not there before.
    private static func watchSpaceChange() -> @Sendable () async -> Bool {
        let posts = NSWorkspace.shared.notificationCenter.notifications(
            named: NSWorkspace.activeSpaceDidChangeNotification,
        )
        let terminals = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: TerminalApp.terminal.rawValue)
                .map(\.processIdentifier),
        )
        let windowsBefore = onScreenWindows()
        return {
            guard await arrives(posts, within: spaceMoveLength) else { return false }
            // The user switching Space during the wait is a Space change too, and a
            // second script from a Space without Terminal's windows would move on
            // to its other full-screen window. macOS's move brings a window of
            // Terminal's on screen that was not before. One on another display, on
            // screen all along, does not count.
            guard onScreenWindows().showsNewWindow(of: terminals, since: windowsBefore) else {
                let name = TerminalApp.terminal.name
                log.info("Focus in \(name, privacy: .public) skips the second step: not its own Space change")
                return false
            }
            return true
        }
    }

    /// The windows on screen now, by number, owner and layer. No name is read.
    private static func onScreenWindows() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int,
                  let owner = info[kCGWindowOwnerPID as String] as? Int32,
                  let layer = info[kCGWindowLayer as String] as? Int
            else { return nil }
            return ScreenWindow(number: number, processID: owner, layer: layer)
        }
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
    /// Terminal's AppleScript. Reads only the tty of other tabs. Skips a
    /// window without an id, such as a hidden one Terminal can keep, which
    /// `window id` cannot name and which would end the search before windows
    /// listed after it. Answers whether it found the tab.
    private static let script = """
    on focustty(target)
        if application id "com.apple.Terminal" is not running then return false
        tell application id "com.apple.Terminal"
            with timeout of 5 seconds
                repeat with winId in (get id of windows)
                    if contents of winId is not missing value then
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
                    end if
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
