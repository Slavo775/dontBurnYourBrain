import DontBurnCore
import Foundation
import Testing

/// What each Focus outcome does to a session's row, as `SessionColumn` follows it.
/// The time limit stops a run whose Focus never reports back, instead of waiting for ever.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SessionColumnFocusTests {
    @Test func `a tab that came forward calls onFocused and clears the row's note`() async throws {
        let column = try sampleColumn(iTerm2: Answers([.timedOut, .focused]))
        column.isShown = true
        var cameForward = 0
        column.onFocused = { cameForward += 1 }

        await column.focusAndWait(Sample.acme)
        #expect(column.notes == [Sample.acme: .timedOut])
        #expect(cameForward == 0)

        await column.focusAndWait(Sample.acme)
        #expect(column.notes.isEmpty)
        #expect(cameForward == 1)
    }

    @Test func `a gone tab's row says so while shown, and leaves once goneNoteLength has passed`() async throws {
        let column = try sampleColumn(iTerm2: Answers([.gone]))
        column.isShown = true

        await column.focusAndWait(Sample.acme)
        #expect(column.notes == [Sample.acme: .gone])
        #expect(column.row(Sample.acme) != nil)

        column.move(to: SessionColumn.goneNoteLength - 1)
        #expect(column.notes == [Sample.acme: .gone])
        #expect(column.row(Sample.acme) != nil)

        column.move(to: SessionColumn.goneNoteLength)
        #expect(column.notes.isEmpty)
        #expect(column.row(Sample.acme) == nil)
        #expect(column.sessionIDs == [Sample.globex, Sample.personal])
    }

    @Test func `a gone tab's session is forgotten at once while the column is hidden`() async throws {
        let column = try sampleColumn(iTerm2: Answers([.gone]))

        await column.focusAndWait(Sample.acme)

        #expect(column.sessionIDs == [Sample.globex, Sample.personal])
        #expect(column.notes.isEmpty)
    }

    @Test(arguments: [FocusOutcome.timedOut, .notRunning, .failed(-1708)], [true, false])
    func `no answer, an editor not running or another error leaves a note only while shown`(
        outcome: FocusOutcome, shown: Bool,
    ) async throws {
        let column = try sampleColumn(iTerm2: Answers([outcome]))
        column.isShown = shown

        await column.focusAndWait(Sample.acme)

        #expect(column.notes == (shown ? [Sample.acme: outcome] : [:]))
        #expect(column.sessionIDs == Sample.all)
    }

    @Test func `a denied Focus leaves no note`() async throws {
        let column = try sampleColumn(terminal: Answers([.denied]))
        column.isShown = true

        await column.focusAndWait(Sample.globex)

        #expect(column.notes.isEmpty)
        #expect(column.sessionIDs == Sample.all)
    }

    /// Hidden, so the permission read that showing starts cannot land after
    /// the Focus and answer for Terminal again.
    @Test func `a denied Focus takes Focus from every row of that terminal, and only that terminal`() async throws {
        let column = try sampleColumn(terminal: Answers([.denied]))
        column.show(.all)
        #expect(column.list.rows.map(\.canFocus) == [true, true, true])

        await column.focusAndWait(Sample.globex)

        #expect(column.terminalFocus.denied == [.terminal])
        #expect(column.row(Sample.acme)?.canFocus == true)
        #expect(column.row(Sample.globex)?.canFocus == false)
        #expect(column.row(Sample.personal)?.canFocus == false)
    }

    @Test func `a Focus that sent nothing changes nothing`() async throws {
        let column = try sampleColumn(iTerm2: Answers([.notSent]))
        column.isShown = true
        var cameForward = 0
        column.onFocused = { cameForward += 1 }
        let before = column.list

        await column.focusAndWait(Sample.acme)

        #expect(column.notes.isEmpty)
        #expect(column.list == before)
        #expect(column.sessionIDs == Sample.all)
        #expect(column.terminalFocus.denied.isEmpty)
        #expect(cameForward == 0)
    }

    @Test func `hiding the column clears every note, and a gone tab's row leaves at once`() async throws {
        let column = try sampleColumn(iTerm2: Answers([.gone]), terminal: Answers([.timedOut]))
        column.isShown = true
        await column.focusAndWait(Sample.acme)
        await column.focusAndWait(Sample.globex)
        #expect(column.notes == [Sample.acme: .gone, Sample.globex: .timedOut])

        column.isShown = false

        #expect(column.notes.isEmpty)
        #expect(column.sessionIDs == [Sample.globex, Sample.personal])
    }

    @Test func `a second Focus while one runs is ignored, and once it ends another one runs`() async throws {
        let hold = Hold()
        let terminal = Answers<FocusOutcome>([.focused])
        let column = try sampleColumn(terminal: terminal, holding: hold)
        column.isShown = true

        column.focus(Sample.acme)
        await hold.entry()
        column.focus(Sample.globex)
        #expect(column.focusing == Sample.acme)

        await withCheckedContinuation { done in
            column.onChange = { done.resume() }
            hold.release()
        }
        column.onChange = nil
        #expect(column.focusing == nil)
        #expect(terminal.calls == 0)

        await column.focusAndWait(Sample.globex)
        #expect(terminal.calls == 1)
    }

    /// The panel stays open after a Focus when it opened after `onFocusStart`,
    /// so the start is told before the Focus ends, once per Focus that runs.
    @Test func `onFocusStart runs before the Focus ends, never for an ignored or unknown one`() async throws {
        let hold = Hold()
        let column = try sampleColumn(holding: hold)
        var events: [String] = []
        column.onFocusStart = { events.append("start") }
        column.onFocused = { events.append("focused") }

        column.focus("00000000-0000-4000-8000-000000000009")
        #expect(events.isEmpty)

        column.focus(Sample.acme)
        await hold.entry()
        column.focus(Sample.globex)
        #expect(events == ["start"])

        await withCheckedContinuation { done in
            column.onChange = { done.resume() }
            hold.release()
        }
        column.onChange = nil
        #expect(events == ["start", "focused"])

        await column.focusAndWait(Sample.globex)
        #expect(events == ["start", "focused", "start", "focused"])
    }
}
