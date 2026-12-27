import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #259: the switch for commands from outside is a value any program of
/// the user can write, so while it is on the app says so. The timer runs over
/// a store in memory, the defaults live in memory, and the test takes the
/// notifications.
@MainActor
struct OutsideCommandsTests {
    /// What was to be shown, in order.
    private final class Notes {
        var bodies: [String] = []
        var titles: [String] = []
    }

    /// Kept so the store outlives the test: without it the models are gone.
    private let container: ModelContainer
    private let countdown: Countdown
    private let defaults = MemoryDefaults()
    private let notes = Notes()

    init() throws {
        container = try ModelStore.inMemory()
        countdown = Countdown(container: container, fixedTime: Sample.start)
    }

    private func commands() -> OutsideCommands {
        OutsideCommands(countdown: countdown, defaults: defaults) { [notes] note in
            notes.titles.append(note.title)
            notes.bodies.append(note.body)
        }
    }

    private func answer(of commands: OutsideCommands, to request: OutsideRequest) throws -> OutsideAnswer {
        try #require(OutsideAnswer(message: commands.answer(request.message)))
    }

    @Test func `the switch is off until it is turned, and is kept under its own key`() {
        #expect(!commands().isOn)

        let commands = commands()
        commands.isOn = true

        #expect(defaults.object(forKey: "outsideCommands.on") as? Bool == true)
        #expect(self.commands().isOn)
        commands.isOn = false
        #expect(!self.commands().isOn)
    }

    @Test func `a value that is no switch is off`() {
        defaults.set("YES" as Any?, forKey: OutsideCommands.isOnKey)

        #expect(!commands().isOn)
    }

    @Test func `while the switch is off a request is refused, and nothing is shown`() throws {
        let commands = commands()

        for request in [OutsideRequest.status, .run("break 15")] {
            #expect(try answer(of: commands, to: request).isRefused)
        }

        #expect(notes.titles.isEmpty)
        #expect(countdown.panel == nil)
    }

    @Test func `the first request after a launch says that commands are on, and later ones what they did`() throws {
        let commands = commands()
        commands.isOn = true

        #expect(try !answer(of: commands, to: .status).isRefused)
        #expect(notes.titles == ["Commands from outside are on"])
        #expect(notes.bodies.first?.contains("Settings, General") == true)

        #expect(try !answer(of: commands, to: .status).isRefused)
        #expect(notes.titles.count == 1)
        #expect(try !answer(of: commands, to: .run("break 15")).isRefused)
        #expect(notes.titles.count == 2)
        #expect(notes.bodies.last == "A command from outside the app did this.")
    }

    @Test func `a first command's notification says that commands are on, and a refused one shows none`() throws {
        let commands = commands()
        commands.isOn = true

        #expect(try answer(of: commands, to: .run("nonsense")).isRefused)
        #expect(notes.titles.isEmpty)
        #expect(try !answer(of: commands, to: .run("break 15")).isRefused)

        #expect(notes.titles.count == 1)
        #expect(notes.titles.first != "Commands from outside are on")
        #expect(notes.bodies.first?.contains("Settings, General") == true)
    }
}
