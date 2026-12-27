import DontBurnCore
import Foundation
import Observation
import os

/// Commands from outside: the hook tool's `run` and `status` commands, which
/// the app takes only while the owner has switched them on in Settings, General.
///
/// The switch is kept in the app's own defaults as `outsideCommands.on`, off
/// until he turns it on, or in memory only without them, as for the sample
/// data. Another program of his can write the defaults too, so a switch that
/// is on never goes unseen: the right-click menu says so while it is, and the
/// first request taken after a launch shows a notification that says so.
///
/// A command is taken as the command bar takes it, and shows a notification
/// of what it did when notifications are allowed. Without the permission it
/// still acts, and the terminal says what it did. The rules and the
/// terminal's lines are ``DontBurnCore/OutsideCommand``'s.
@MainActor
@Observable
final class OutsideCommands {
    static let isOnKey = "outsideCommands.on"

    /// Whether commands from outside are taken.
    var isOn: Bool {
        didSet {
            defaults?.set(isOn, forKey: Self.isOnKey)
            onSwitch?()
        }
    }

    /// Called after the switch was turned, on or off.
    @ObservationIgnored var onSwitch: (() -> Void)?

    @ObservationIgnored private let countdown: Countdown
    @ObservationIgnored private let defaults: UserDefaults?
    /// Shows a notification, at once when notifications are allowed.
    @ObservationIgnored private let notify: (AlertNote) -> Void
    /// Whether a request was taken since the app started.
    @ObservationIgnored private var hasTaken = false
    @ObservationIgnored private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "commands")

    /// Commands taken on `countdown`, with the switch kept in `defaults`, or
    /// in memory when it is `nil`. `notify` shows a notification, those of
    /// `countdown` unless a test takes them.
    init(countdown: Countdown, defaults: UserDefaults?, notify: ((AlertNote) -> Void)? = nil) {
        self.countdown = countdown
        self.defaults = defaults
        self.notify = notify ?? { [alerts = countdown.alerts] in alerts?.notifyCommand($0) }
        // Asked as an object, so a missing key is off and every other kind of value too.
        isOn = defaults?.object(forKey: Self.isOnKey) as? Bool ?? false
    }

    /// The answer to the hook tool's `message`, once the command it holds was
    /// taken or refused.
    func answer(_ message: Data) -> Data {
        let answer: OutsideAnswer
        do throws(OutsideRefusal) {
            answer = try OutsideAnswer(text: take(OutsideCommand.request(in: message, isOn: isOn)))
        } catch {
            answer = OutsideAnswer(refusal: error)
        }
        // Never the text: workspace names and issue keys are the owner's.
        log.info("\(answer.isRefused ? "Refused" : "Took", privacy: .public) a request from outside")
        return answer.message
    }

    /// Takes `request` and returns what the terminal prints, or throws why it is refused.
    private func take(_ request: OutsideRequest) throws(OutsideRefusal) -> String {
        // Settled first, so the command meets the timer as it is now.
        countdown.reschedule()
        switch request {
        case .status:
            tell(nil)
            return OutsideCommand.statusText(of: countdown.panel)
        case let .run(text):
            let action = try OutsideCommand.action(
                for: text, in: countdown.state, workspaces: countdown.workspaces,
                dueBreakMinutes: countdown.panel?.dueBreakMinutes, lastBreakMinutes: countdown.breakMinutes,
                dayOff: countdown.dayOff,
            )
            // Without a store the countdown takes nothing, and says nothing failed.
            guard countdown.hasStore, countdown.take(action) else { throw .failed }
            tell(action.doneTitle)
            return OutsideCommand.doneText(for: action)
        }
    }

    /// Shows what a command did, titled `title`, or for the first request
    /// since the app started, also one that only asked, that the switch is on.
    private func tell(_ title: String?) {
        if let note = AlertNote.outsideCommand(title, isFirst: !hasTaken) {
            notify(note)
        }
        hasTaken = true
    }
}

extension AlertNote {
    /// What a request from outside did, titled `title`, or, with `nil`, that
    /// it asked what the timer shows, which only the first one since the app
    /// started tells. The first one says that commands are on, and where the switch is.
    static func outsideCommand(_ title: String?, isFirst: Bool) -> AlertNote? {
        switch (title, isFirst) {
        case let (title?, true):
            AlertNote((title, String(localized: """
            A command from outside the app did this, the first since the app started. \
            The switch for these commands is in Settings, General.
            """)))
        case let (title?, false):
            AlertNote((title, String(localized: "A command from outside the app did this.")))
        case (nil, true):
            AlertNote((String(localized: "Commands from outside are on"), String(localized: """
            One asked what the timer shows, the first since the app started. \
            The switch for these commands is in Settings, General.
            """)))
        case (nil, false):
            nil
        }
    }
}

private extension BarAction {
    /// The notification's title once the action was taken, such as "Started Acme for 2 h".
    var doneTitle: String {
        switch self {
        case let .start(workspace, minutes, .key(key, _)?):
            String(localized: "Started \(workspace.name.shownName) for \(blockLength(minutes)) on \(key)")
        case let .start(workspace, minutes, _), let .startWithoutIssue(workspace, minutes):
            String(localized: "Started \(workspace.name.shownName) for \(blockLength(minutes))")
        case .pause: String(localized: "Paused the block")
        case .resume: String(localized: "Resumed the block")
        case let .startBreak(minutes), let .plannedBreak(minutes):
            String(localized: "Started a \(blockLength(minutes)) break")
        case .endBreak: String(localized: "Ended the break")
        case .extend: String(localized: "Added 15 minutes")
        case .endBlock: String(localized: "Ended the block")
        // Never taken from outside, see OutsideCommand.isAllowed(_:).
        case .takeDayOff, .takeBackDayOff: ""
        case .startPlanned: String(localized: "Started the planned block")
        }
    }
}
