import DontBurnCore
import Foundation
import Testing

/// Terminal's adapter with every step that reaches the system faked: the
/// session's process holds the ttys of `ttys` in turn, the permission ask
/// answers `ask`, each script answers `scripts`, and a Space change comes
/// after the first script when `spaceChange` says so.
private func terminalTab(
    ttys: Answers<String?> = Answers(["ttys004"]),
    ask: Answers<FocusOutcome?> = Answers([nil]),
    scripts: Answers<FocusOutcome> = Answers([.focused]),
    spaceChange: Bool = false,
) -> TerminalTabFocus {
    TerminalTabFocus(
        askToControl: { _ in ask.next() },
        focusTab: { device in
            #expect(device == "/dev/ttys004")
            return scripts.next()
        },
        ttyOfProcess: { _ in ttys.next() },
        watchSpaceChange: { { spaceChange } },
    )
}

// MARK: - Terminal's second script

@Test func `the Terminal script runs again after a Space change while the session holds its tty`() async throws {
    let scripts = Answers<FocusOutcome>([.focused, .timedOut])
    let session = try Sample.globexSession()

    let outcome = await terminalTab(scripts: scripts, spaceChange: true).focus(session)

    #expect(scripts.calls == 2)
    #expect(outcome == .timedOut)
}

@Test func `the Terminal script runs once when no Space change comes`() async throws {
    let scripts = Answers<FocusOutcome>([.focused])
    let session = try Sample.globexSession()

    let outcome = await terminalTab(scripts: scripts, spaceChange: false).focus(session)

    #expect(scripts.calls == 1)
    #expect(outcome == .focused)
}

@Test(arguments: [FocusOutcome.gone, .denied, .timedOut, .failed(-1708)])
func `the Terminal script runs once when it did not bring the tab forward, and its outcome is returned`(
    first: FocusOutcome,
) async throws {
    let scripts = Answers<FocusOutcome>([first, .focused])
    let session = try Sample.globexSession()

    let outcome = await terminalTab(scripts: scripts, spaceChange: true).focus(session)

    #expect(scripts.calls == 1)
    #expect(outcome == first)
}

@Test func `a tty lost before the second script answers gone, with no second script`() async throws {
    let scripts = Answers<FocusOutcome>([.focused])
    let session = try Sample.globexSession()

    let outcome = await terminalTab(ttys: Answers(["ttys004", "ttys004", nil]), scripts: scripts, spaceChange: true)
        .focus(session)

    #expect(scripts.calls == 1)
    #expect(outcome == .gone)
}

@Test(arguments: [FocusOutcome.denied, .gone, .failed(-1744)])
func `a refusal from the permission ask is returned, and no script is sent`(refusal: FocusOutcome) async throws {
    let scripts = Answers<FocusOutcome>([.focused])
    let session = try Sample.globexSession()

    let outcome = await terminalTab(ask: Answers([refusal]), scripts: scripts, spaceChange: true).focus(session)

    #expect(scripts.calls == 0)
    #expect(outcome == refusal)
}

/// `asks` 0: the tty is lost before anything is sent. 1: it is lost while
/// the permission prompt waits for the user.
@Test(arguments: [0, 1])
func `a tty lost before the first script, or over the permission prompt, answers gone with no script`(
    asks: Int,
) async throws {
    let ask = Answers<FocusOutcome?>([nil])
    let scripts = Answers<FocusOutcome>([.focused])
    let session = try Sample.globexSession()
    let ttys = Answers<String?>(Array(repeating: "ttys004", count: asks) + [nil])

    let outcome = await terminalTab(ttys: ttys, ask: ask, scripts: scripts, spaceChange: true).focus(session)

    #expect(ask.calls == asks)
    #expect(scripts.calls == 0)
    #expect(outcome == .gone)
}

// MARK: - The locked screen

@MainActor
@Test(arguments: [true, false])
func `a Focus sends nothing while the screen reads as locked`(locked: Bool) async throws {
    let outcomes = Answers<FocusOutcome>([.focused])
    let focus = TerminalFocus(
        isSample: false,
        adapters: [FakeTerminal(terminal: .terminal, outcomes: outcomes)],
        readPermission: { _ in .allowed },
        isScreenLocked: { locked },
    )
    let session = try Sample.globexSession()

    let outcome = await focus.focus(session)

    #expect(outcome == (locked ? .notSent : .focused))
    #expect(outcomes.calls == (locked ? 0 : 1))
}

// MARK: - Terminals and editors that are not installed

/// A `TerminalFocus` outside the sample data, with no adapter, where only
/// `installed` reads as installed and `standIn` names the stand-in's apps.
/// Each terminal's permission read answers `allowed` and is counted in
/// `reads`, so a test sees which terminals were asked.
@MainActor
private func installedFocus(
    installed: Set<TerminalApp>,
    standIn: Set<TerminalApp> = [],
    reads: [TerminalApp: Answers<AutomationPermission>],
) -> TerminalFocus {
    TerminalFocus(
        isSample: false,
        notInstalled: standIn,
        adapters: [],
        isInstalled: { installed.contains($0) },
        readPermission: { terminal in reads[terminal]?.next() ?? .unknown },
        isScreenLocked: { false },
    )
}

@MainActor
@Test(arguments: [[], [TerminalApp.iTerm2], [.terminal], [.iTerm2, .terminal]] as [Set<TerminalApp>])
func `a terminal that is not installed reads as not installed, and macOS is not asked about it`(
    missing: Set<TerminalApp>,
) async {
    let reads = [TerminalApp.iTerm2: Answers<AutomationPermission>([.allowed]), .terminal: Answers([.notRunning])]
    let focus = installedFocus(installed: Set(TerminalApp.allCases).subtracting(missing), reads: reads)

    await focus.readPermissions()

    #expect(focus.permission(of: .iTerm2) == (missing.contains(.iTerm2) ? .notInstalled : .allowed))
    #expect(focus.permission(of: .terminal) == (missing.contains(.terminal) ? .notInstalled : .notRunning))
    #expect(reads[.iTerm2]?.calls == (missing.contains(.iTerm2) ? 0 : 1))
    #expect(reads[.terminal]?.calls == (missing.contains(.terminal) ? 0 : 1))
}

@MainActor
@Test func `an installed terminal that is not running still reads as not running`() async {
    let reads = [TerminalApp.iTerm2: Answers<AutomationPermission>([.notRunning]), .terminal: Answers([.notRunning])]
    let focus = installedFocus(installed: Set(TerminalApp.allCases), reads: reads)

    await focus.readPermissions()

    #expect(focus.permission(of: .iTerm2) == .notRunning)
    #expect(focus.permission(of: .terminal) == .notRunning)
}

@MainActor
@Test func `a terminal installed again is read again`() async {
    var installed: Set<TerminalApp> = [.terminal]
    let reads = [TerminalApp.iTerm2: Answers<AutomationPermission>([.notAsked]), .terminal: Answers([.allowed])]
    let focus = TerminalFocus(
        isSample: false,
        adapters: [],
        isInstalled: { installed.contains($0) },
        readPermission: { terminal in reads[terminal]?.next() ?? .unknown },
        isScreenLocked: { false },
    )
    await focus.readPermissions()
    #expect(focus.permission(of: .iTerm2) == .notInstalled)

    installed.insert(.iTerm2)
    await focus.readPermissions()

    #expect(focus.permission(of: .iTerm2) == .notAsked)
    #expect(reads[.iTerm2]?.calls == 1)
}

@MainActor
@Test func `the stand-in makes an installed terminal read as not installed, outside the sample data`() async {
    let reads = [TerminalApp.iTerm2: Answers<AutomationPermission>([.allowed]), .terminal: Answers([.allowed])]
    let focus = installedFocus(installed: Set(TerminalApp.allCases), standIn: [.terminal], reads: reads)

    await focus.readPermissions()

    #expect(focus.permission(of: .terminal) == .notInstalled)
    #expect(focus.permission(of: .iTerm2) == .allowed)
    #expect(reads[.terminal]?.calls == 0)
    #expect(reads[.iTerm2]?.calls == 1)
}

@MainActor
@Test func `an editor that is not installed is left out, and the stand-in leaves out an installed one`() {
    let reads = [TerminalApp.iTerm2: Answers<AutomationPermission>([.allowed]), .terminal: Answers([.allowed])]
    let missing = installedFocus(installed: [.iTerm2, .terminal], reads: reads)
    let standIn = installedFocus(
        installed: Set(TerminalApp.allCases), standIn: [.visualStudioCode, .cursor], reads: reads,
    )

    missing.readEditors()
    standIn.readEditors()

    #expect(missing.installedEditors.isEmpty)
    #expect(standIn.installedEditors.isEmpty)
}

@MainActor
@Test func `the sample data reads every app as installed, without asking the system`() async {
    let systemReads = Answers<Bool>([false])
    let permissionReads = Answers<AutomationPermission>([.denied])
    let focus = TerminalFocus(
        isSample: true,
        adapters: [],
        isInstalled: { _ in systemReads.next() },
        readPermission: { _ in permissionReads.next() },
        isScreenLocked: { false },
    )

    focus.readEditors()
    await focus.readPermissions()

    #expect(focus.permission(of: .iTerm2) == .allowed)
    #expect(focus.permission(of: .terminal) == .allowed)
    #expect(focus.installedEditors == [.visualStudioCode: true, .cursor: true])
    #expect(systemReads.calls == 0)
    #expect(permissionReads.calls == 0)
}

@MainActor
@Test(arguments: [
    [TerminalApp.iTerm2], [.terminal], [.iTerm2, .terminal], [.visualStudioCode], [.cursor, .iTerm2],
] as [Set<TerminalApp>])
func `with the sample data, the stand-in's apps read as not installed and every other as installed`(
    standIn: Set<TerminalApp>,
) async {
    let systemReads = Answers<Bool>([false])
    let focus = TerminalFocus(
        isSample: true,
        notInstalled: standIn,
        adapters: [],
        isInstalled: { _ in systemReads.next() },
        readPermission: { _ in .denied },
        isScreenLocked: { false },
    )

    focus.readEditors()
    await focus.readPermissions()

    for terminal in TerminalFocus.terminals {
        #expect(focus.permission(of: terminal) == (standIn.contains(terminal) ? .notInstalled : .allowed))
    }
    let editors = TerminalFocus.editors.filter { !standIn.contains($0) }
    #expect(focus.installedEditors == Dictionary(uniqueKeysWithValues: editors.map { ($0, true) }))
    #expect(focus.denied.isEmpty)
    #expect(systemReads.calls == 0)
}
