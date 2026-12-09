import AppKit
import CoreServices
import DontBurnCore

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
    /// event parameter, never into the script's text. Sends nothing while the
    /// screen is locked, read for each script, because Terminal's second one
    /// can follow the first by up to a second.
    @concurrent
    nonisolated static func call(_ source: String, handler: String, with argument: String) async -> FocusOutcome {
        guard !isScreenLocked else { return .notSent }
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
