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
