import DontBurnCore
import Foundation
import SwiftData
import Testing

private typealias Modifiers = GlobalShortcut.Modifiers

/// Card #152: the command bar's keys and taking a result, as
/// `CommandBarModel` decides them. Each expected outcome is what
/// `CommandBarController.handleKey(_:)`, `startQuick(_:)` and `take(_:)` did
/// on main: `passOn` where they returned false, `used` where they returned
/// true and did nothing more, `close`, `take` and `start` where they called
/// those, and the same selection, failed row and question after each.
@MainActor
struct CommandBarModelTests {
    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let countdown: Countdown
    private let model: CommandBarModel

    /// A bar over the sample data and its own tasks at the sample's time,
    /// with nothing running and no day off, and an empty field. "globex
    /// import" lists two starts on Data platform's tasks, then the start
    /// without an issue.
    init() throws {
        container = try ModelStore.inMemory()
        try SampleData.seed(into: container.mainContext, now: Sample.start)
        try SampleData.seedOwnTasks(into: container.mainContext)
        countdown = Countdown(container: container, fixedTime: Sample.start)
        model = CommandBarModel(countdown: countdown)
        try #require(countdown.state == .idle)
        try #require(countdown.workspaces.map(\.name) == ["Acme", "Globex", "Personal"])
    }

    private func workspace(_ name: String) throws -> Workspace {
        try #require(countdown.workspaces.first { $0.name == name })
    }

    /// The field holding `text`, with at least `count` results.
    private func typing(_ text: String, results count: Int = 3) throws {
        model.text = text
        try #require(model.results.count >= count, "\(model.results.count) results for \(text)")
    }

    private func key(
        _ keyCode: Int, _ typed: String = "", _ modifiers: Modifiers = [], repeat isRepeat: Bool = false,
    ) -> PressedKey {
        PressedKey(keyCode: keyCode, characters: typed, modifiers: modifiers, isRepeat: isRepeat)
    }

    private var escape: PressedKey {
        key(53, "\u{1B}")
    }

    private var upArrow: PressedKey {
        key(126, "\u{F700}")
    }

    private var downArrow: PressedKey {
        key(125, "\u{F701}")
    }

    private func returnKey(
        _ modifiers: Modifiers = [], repeat isRepeat: Bool = false, keypad: Bool = false,
    ) -> PressedKey {
        key(keypad ? 76 : 36, keypad ? "\u{3}" : "\r", modifiers, repeat: isRepeat)
    }

    /// The number key `number` on the row of digits.
    private func digit(_ number: Int, _ modifiers: Modifiers = [], repeat isRepeat: Bool = false) -> PressedKey {
        key([29, 18, 19, 20, 21, 23, 22, 26, 28, 25][number], "\(number)", modifiers, repeat: isRepeat)
    }

    // MARK: - Keys

    @Test func `while an input method composes every key is the field's`() throws {
        try typing("globex import")
        _ = model.press(downArrow, isComposing: false)

        let keys = [escape, upArrow, downArrow, returnKey(), returnKey(keypad: true), returnKey(.command), digit(1)]
        for pressed in keys {
            #expect(model.press(pressed, isComposing: true) == .passOn, "\(pressed)")
        }
        #expect(model.selection == 1)
        model.text = ""
        #expect(model.press(digit(1), isComposing: true) == .passOn)
        #expect(model.confirming == nil)
    }

    @Test func `the Escape key closes the bar with any modifier, held or not, whatever is typed`() {
        for text in ["", "globex import"] {
            model.text = text
            for modifiers in [Modifiers(), .command, .option, .shift, .all] {
                #expect(model.press(key(53, "\u{1B}", modifiers), isComposing: false) == .close)
                #expect(model.press(key(53, "\u{1B}", modifiers, repeat: true), isComposing: false) == .close)
            }
        }
    }

    @Test func `the arrows move the selection within the results, stop at the first and the last, and move on repeats`(
    ) throws {
        try typing("globex import")
        let last = model.results.count - 1

        #expect(model.press(upArrow, isComposing: false) == .used)
        #expect(model.selection == 0)
        #expect(model.press(downArrow, isComposing: false) == .used)
        #expect(model.selection == 1)
        #expect(model.press(key(125, "\u{F701}", repeat: true), isComposing: false) == .used)
        #expect(model.selection == 2)
        for _ in 0 ... last {
            _ = model.press(downArrow, isComposing: false)
        }
        #expect(model.selection == last)
        #expect(model.press(key(126, "\u{F700}", repeat: true), isComposing: false) == .used)
        #expect(model.selection == last - 1)
    }

    @Test func `with no result the arrows keep the selection on the first row`() {
        model.text = "zzzz"
        #expect(model.results.isEmpty)

        #expect(model.press(downArrow, isComposing: false) == .used)
        #expect(model.selection == 0)
        #expect(model.press(upArrow, isComposing: false) == .used)
        #expect(model.selection == 0)
        #expect(model.press(returnKey(), isComposing: false) == .take(0))
    }

    @Test func `the Return or Enter key takes the selected result, command Return the row it names, once while held`(
    ) throws {
        try typing("globex import")
        _ = model.press(downArrow, isComposing: false)

        #expect(model.press(returnKey(), isComposing: false) == .take(1))
        #expect(model.press(returnKey(keypad: true), isComposing: false) == .take(1))
        #expect(model.press(returnKey(.shift), isComposing: false) == .take(1))
        #expect(model.press(returnKey(.option), isComposing: false) == .take(1))
        #expect(model.press(returnKey(.command), isComposing: false) == .take(model.commandReturnSelection))
        #expect(model.press(returnKey([.command, .shift], keypad: true), isComposing: false)
            == .take(model.commandReturnSelection))
        #expect(model.press(returnKey(repeat: true), isComposing: false) == .used)
        #expect(model.press(returnKey(.command, repeat: true, keypad: true), isComposing: false) == .used)
    }

    @Test func `with the field empty 1 to 3 start the first three workspaces at once`() throws {
        for (number, name) in [(1, "Acme"), (2, "Globex"), (3, "Personal")] {
            #expect(try model.press(digit(number), isComposing: false) == .start(workspace(name)))
        }
        #expect(try model.press(key(83, "1"), isComposing: false) == .start(workspace("Acme")))
        #expect(try model.press(digit(2, .shift), isComposing: false) == .start(workspace("Globex")))
        #expect(model.text.isEmpty)
    }

    @Test func `a held number with the field empty is the bar's but starts nothing`() {
        for number in 1 ... 3 {
            #expect(model.press(digit(number, repeat: true), isComposing: false) == .used)
        }
        #expect(model.confirming == nil)
    }

    @Test func `a number past three, typed text, or command, control or option with it types into the field`() {
        for number in [0, 4, 5, 9] {
            #expect(model.press(digit(number), isComposing: false) == .passOn, "\(number)")
            #expect(model.press(digit(number, repeat: true), isComposing: false) == .passOn, "held \(number)")
        }
        for modifiers in [Modifiers.command, .control, .option, [.command, .shift]] {
            #expect(model.press(digit(1, modifiers), isComposing: false) == .passOn, "\(modifiers)")
        }
        #expect(model.press(key(0, "a"), isComposing: false) == .passOn)
        model.text = "a"
        #expect(model.press(digit(1), isComposing: false) == .passOn)
        #expect(model.press(digit(1, repeat: true), isComposing: false) == .passOn)
    }

    @Test func `a number for a workspace that is off asks first, with its start selected, and not while held`() throws {
        let globex = try workspace("Globex")
        try #require(countdown.takeDayOff(for: globex))

        #expect(model.press(digit(2, repeat: true), isComposing: false) == .used)
        #expect(model.text.isEmpty)
        #expect(model.confirming == nil)

        #expect(model.press(digit(2), isComposing: false) == .used)
        #expect(model.text == "Globex")
        let asked = try #require(model.confirming)
        #expect(model.results[asked].timeOff != nil)
        #expect(model.results[asked].action.startedWorkspace?.id == globex.id)
        #expect(model.selection == asked)
        #expect(model.press(returnKey(), isComposing: false) == .take(asked))
        #expect(model.press(digit(1), isComposing: false) == .passOn)
    }

    // MARK: - Taking a result

    @Test func `an index outside the results takes nothing`() throws {
        try typing("globex import")
        let timer = FakeTimer()

        for index in [-1, model.results.count, Int.max] {
            #expect(!model.take(index, with: timer.take))
        }
        #expect(timer.taken.isEmpty)
        #expect(model.failedSelection == nil)
    }

    @Test func `a refused result stays and is not taken`() throws {
        model.text = "pause"
        let refused = try #require(model.results.firstIndex { $0.refusal != nil })
        let timer = FakeTimer()

        #expect(!model.take(refused, with: timer.take))
        #expect(timer.taken.isEmpty)
        #expect(model.failedSelection == nil)
        #expect(model.confirming == nil)
    }

    @Test func `a start for a workspace that is off asks once, then marks the time off worked anyway and is taken`(
    ) throws {
        let globex = try workspace("Globex")
        try #require(countdown.takeDayOff(for: globex))
        try typing("globex", results: 1)
        let start = try #require(model.results.firstIndex { $0.timeOff != nil })
        let timer = FakeTimer()

        #expect(!model.take(start, with: timer.take))
        #expect(model.confirming == start)
        #expect(timer.taken.isEmpty)
        #expect(countdown.dayOff.off(globex.id) != nil)

        let action = model.results[start].action
        #expect(model.take(start, with: timer.take))
        #expect(timer.taken == [action])
        #expect(countdown.dayOff.off(globex.id) == nil)
        #expect(model.failedSelection == nil)
    }

    @Test func `a result the timer refuses stays as failed, and one it takes does not`() throws {
        try typing("globex import")
        let timer = FakeTimer()
        timer.takes = false

        #expect(!model.take(1, with: timer.take))
        #expect(timer.taken == [model.results[1].action])
        #expect(model.failedSelection == 1)

        timer.takes = true
        #expect(model.take(0, with: timer.take))
        #expect(timer.taken == [model.results[1].action, model.results[0].action])
        #expect(model.failedSelection == 1)
        #expect(model.confirming == nil)
    }

    // MARK: - The field

    @Test func `a changed text selects the first row again and forgets the failed and asked rows, not the same text`(
    ) throws {
        try typing("globex import")
        _ = model.press(downArrow, isComposing: false)
        model.failedSelection = 1
        model.confirming = 1

        model.text = "globex import"
        #expect(model.selection == 1)
        #expect(model.failedSelection == 1)
        #expect(model.confirming == 1)

        model.text = "acme 2h"
        #expect(model.selection == 0)
        #expect(model.failedSelection == nil)
        #expect(model.confirming == nil)
    }

    @Test func `clear empties the field and forgets the selection, the failed and the asked rows`() throws {
        try typing("globex import")
        _ = model.press(downArrow, isComposing: false)
        model.failedSelection = 1
        model.confirming = 1

        model.clear()
        #expect(model.text.isEmpty)
        #expect(model.selection == 0)
        #expect(model.failedSelection == nil)
        #expect(model.confirming == nil)
    }
}

/// Stands in for the countdown taking a result: keeps what it was asked to
/// take, and answers `takes`.
@MainActor
private final class FakeTimer {
    var taken: [BarAction] = []
    var takes = true

    func take(_ action: BarAction) -> Bool {
        taken.append(action)
        return takes
    }
}

/// Card #277: the open tasks of the Tasks app, which the bar reads when it opens.
@MainActor
struct CommandBarOpenTaskTests {
    @Test func `the open tasks are read once for an opening, and a number typed then starts on one`() async throws {
        // Kept for the whole test: SwiftData resets the models of a container that is gone.
        let container = try ModelStore.inMemory()
        let context = container.mainContext
        try SampleData.seed(into: context, now: Sample.start)
        let trackers = TrackerConnections(secrets: InMemorySecrets(), samples: SampleTrackers())
        let account = try await trackers.connectTasksApp(in: context)
        let project = try #require(try context.fetch(FetchDescriptor<Project>()).first { $0.name == "Data platform" })
        project.useTracker(account)
        project.trackerScope = "data-platform"
        let countdown = Countdown(container: container, fixedTime: Sample.start)
        let model = CommandBarModel(countdown: countdown, trackers: trackers)
        model.text = "globex T-42"
        // Until they are read, the number is a Jira key that no project of Globex uses, so no row starts on it.
        let globex = try #require(countdown.workspaces.first { $0.name == "Globex" })
        let minutes = globex.defaultBlockMinutes
        let refusal = BarRefusal.noProject(prefix: "T")
        #expect(model.results == [
            BarResult(.start(globex, minutes: minutes, issue: .refused(refusal)), refusal: refusal),
            BarResult(.startWithoutIssue(globex, minutes: minutes)),
        ])

        await model.readOpenIssues()

        guard case let .start(workspace, _, .open(issue, found)?)? = model.results.first?.action else {
            Testing.Issue.record("no start on the task: \(model.results.count) results")
            return
        }
        #expect(workspace.name == "Globex")
        #expect(issue == SampleData.tasksAppTasks[0])
        #expect(found === project)
        withExtendedLifetime(container) {}
    }
}
