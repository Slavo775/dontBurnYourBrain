import Foundation

// The Focus button's rules. The handles come from the hook's event channel,
// from outside the app, so only the shape a terminal itself gives out is
// taken, a Terminal tty only while the session's process still holds it, and
// an editor is sent only a folder the app is sure of. The app sends the Apple
// events and opens the folders, in `Apps/Mac/TerminalFocus.swift`.

/// What the Focus button finds a session's tab or window by.
public enum FocusHandle: Equatable, Sendable {
    /// iTerm2's unique ID of the session, a UUID.
    case iTerm2(sessionID: String)
    /// The name of the tab's tty in Terminal, such as `ttys004`.
    case terminal(tty: String)
    /// VS Code or Cursor, which name no tab. The window is found by the
    /// session's folder when ``AgentSession/editorFolder(isDirectory:)``
    /// gives one, and otherwise only the editor comes forward.
    case editor(TerminalApp)

    /// The terminal app or editor the handle belongs to.
    public var terminal: TerminalApp {
        switch self {
        case .iTerm2: .iTerm2
        case .terminal: .terminal
        case let .editor(editor): editor
        }
    }

    /// Whether `name` is the name macOS gives a terminal tab's tty: `ttys`
    /// and three ASCII digits, as `devname` returns it. macOS gives out at
    /// most 999 of them.
    public static func isTTYName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return bytes.count == 7 && name.hasPrefix("ttys")
            && bytes.dropFirst(4).allSatisfy { (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) }
    }
}

public extension AgentSession {
    /// The handle the Focus button brings the session's tab or window forward
    /// by, or `nil` when the session gets no Focus button: it names no
    /// terminal or editor the app knows, as a remote or container session
    /// does, or the hook sent no handle of the right shape for Terminal or
    /// iTerm2, or it runs inside tmux or GNU screen. Otherwise a session in
    /// VS Code or Cursor always has one.
    ///
    /// Inside a multiplexer the tty is the multiplexer's own, which no tab
    /// holds, and the terminal's bundle identifier and `ITERM_SESSION_ID`
    /// are those its server started with, so they can name another tab, or
    /// even another terminal or editor.
    ///
    /// Checked here, where it is used, so a session read back from the file is checked too.
    var focusHandle: FocusHandle? {
        guard isInsideMultiplexer != true else { return nil }
        return switch terminalBundleIdentifier.flatMap(TerminalApp.init(rawValue:)) {
        case .iTerm2: tabID.flatMap { UUID(uuidString: $0) == nil ? nil : .iTerm2(sessionID: $0) }
        case .terminal: tty.flatMap { FocusHandle.isTTYName($0) ? .terminal(tty: $0) : nil }
        case .visualStudioCode: .editor(.visualStudioCode)
        case .cursor: .editor(.cursor)
        case nil: nil
        }
    }

    /// The folder Focus opens in the session's editor, which brings forward
    /// the window that has exactly this folder open, or `nil` when Focus only
    /// brings the editor forward, because the app is not sure a window has it.
    ///
    /// Only the working folder of the `SessionStart` the session's process
    /// began with, as an absolute path with no empty, `.` or `..` part and no
    /// NUL, whose `.git` is a directory, as `isDirectory` tells for
    /// `<folder>/.git`. So a worktree or a submodule, whose `.git` is a file,
    /// any folder inside a repository, and a session the app first saw
    /// through another event get `nil`. The folder above is never tried:
    /// opening a folder no window has opens a new window, or, with the
    /// editor's `window.openFoldersInNewWindow` set to `"off"`, puts it in
    /// place of the folder of the user's last window.
    ///
    /// Asks `isDirectory` at most once, and only for a folder of that shape.
    func editorFolder(isDirectory: (String) -> Bool) -> String? {
        let parts = folder.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard folderIsFromSessionStart == true, folder.hasPrefix("/"), !folder.utf8.contains(0),
              !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              isDirectory(folder + "/.git")
        else { return nil }
        return folder
    }

    /// Whether the session's `claude` process still runs and still holds the
    /// tty the session recorded, as `ttyOfProcess` reads it.
    ///
    /// A tty goes to a new tab as soon as its own closes, so Terminal is never
    /// sent a tty without this. A process that is gone has no tty.
    ///
    /// ponytail: a process ID given to a new process in a tab that got the same
    /// tty passes. Compare the process's start time when that matters.
    func stillHoldsTTY(lookingUp ttyOfProcess: (Int32) -> String?) -> Bool {
        guard processID > 0, let tty else { return false }
        return ttyOfProcess(processID) == tty
    }
}

/// The controlling terminal of a process.
public enum TerminalDevice {
    /// The name of the tty of process `processID`, such as `ttys004`, or `nil`
    /// when it has none or is gone. One `sysctl` call, not a list of every process.
    public static func name(ofProcess processID: Int32) -> String? {
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processID]
        // A process that is gone leaves the size at 0.
        guard sysctl(&name, u_int(name.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
        let device = process.kp_eproc.e_tdev
        // NODEV, (dev_t)-1, which Swift does not import.
        guard device != -1, let path = devname(device, S_IFCHR) else { return nil }
        return String(cString: path)
    }
}

public extension FolderPath {
    /// Whether `path` is a directory itself: not a file, and not a symlink to
    /// a directory, since `lstat(2)` does not follow the last part.
    static func isDirectory(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }
}

/// Whether macOS lets the app send a terminal Apple events.
public enum AutomationPermission: Equatable, Sendable {
    /// The user allowed it.
    case allowed
    /// The user refused it. Only System Settings can change that.
    case denied
    /// macOS has not asked the user yet.
    case notAsked
    /// The terminal is not running, so macOS cannot tell.
    case notRunning
    /// The terminal is not installed. macOS answers as for ``notRunning``,
    /// so the app reads this from whether an app has the bundle identifier.
    case notInstalled
    /// Not read yet, or an answer the app does not know.
    case unknown

    /// The permission `status` says, as `AEDeterminePermissionToAutomateTarget` returns it.
    public init(status: Int32) {
        switch status {
        case 0: self = .allowed
        // errAEEventNotPermitted
        case -1743: self = .denied
        // errAEEventWouldRequireUserConsent
        case -1744: self = .notAsked
        // procNotFound
        case -600: self = .notRunning
        default: self = .unknown
        }
    }
}

/// What came of pressing Focus.
public enum FocusOutcome: Equatable, Sendable {
    /// The tab came forward.
    case focused
    /// The tab is gone: no tab holds the handle, the session's process no
    /// longer holds its tty, or the terminal is not running. Nothing was brought forward.
    case gone
    /// macOS does not let the app control the terminal.
    case denied
    /// The terminal did not answer in time, usually because a dialog is open on screen.
    case timedOut
    /// The editor is not running. Nothing was sent, so it was not started.
    case notRunning
    /// Nothing was sent: the screen is locked, the session has no handle, or
    /// the sample data is shown.
    case notSent
    /// Another Apple event error, by its number.
    case failed(Int)

    /// The outcome of a focus script that answered whether it `found` the
    /// tab, or failed with the Apple event error `errorNumber`.
    public init(found: Bool, errorNumber: Int?) {
        switch errorNumber {
        case nil: self = found ? .focused : .gone
        // errAEEventNotPermitted
        case -1743: self = .denied
        // errAETimeout
        case -1712: self = .timedOut
        // procNotFound and connectionInvalid: the terminal is not running, or quit meanwhile.
        case -600, -609: self = .gone
        case let number?: self = .failed(number)
        }
    }
}

/// A window the window server lists as on screen, in plain values.
public struct ScreenWindow: Equatable, Sendable {
    /// The window server's number for the window, which it keeps while the window exists.
    public var number: Int
    /// The process that owns the window.
    public var processID: Int32
    /// The window's layer: 0 for normal windows, more for panels, menus and the menu bar.
    public var layer: Int

    /// A window numbered `number`, owned by `processID`, at `layer`.
    public init(number: Int, processID: Int32, layer: Int) {
        self.number = number
        self.processID = processID
        self.layer = layer
    }
}

public extension [ScreenWindow] {
    /// Whether a normal window of one of `processIDs` is on screen here that was not in `earlier`.
    ///
    /// After Terminal's first focus script, a Space change with such a window
    /// is taken as Terminal's own move. The user's swipe to a Space without
    /// Terminal's windows shows none, and a window of Terminal's that stayed on
    /// screen, as on another display, says nothing about the change.
    func showsNewWindow(of processIDs: Set<Int32>, since earlier: [ScreenWindow]) -> Bool {
        func normal(_ windows: [ScreenWindow]) -> Set<Int> {
            Set(windows.filter { $0.layer == 0 && processIDs.contains($0.processID) }.map(\.number))
        }
        return !normal(self).isSubset(of: normal(earlier))
    }
}
