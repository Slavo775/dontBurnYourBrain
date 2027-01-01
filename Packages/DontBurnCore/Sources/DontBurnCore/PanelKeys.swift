/// Which page the compact panel shows.
public enum PanelPage: Sendable {
    /// The running block, or the quick start list when nothing runs.
    case main
    /// "Switch to", while a block runs.
    case switching
    /// The custom block form, while nothing runs.
    case customBlock
    /// "Break for", the break's lengths, while working or with nothing running.
    case breakLength
    /// The issue picker, for the custom block or the running block.
    case issue
    /// The form that says something of the issue of the running block, or of
    /// the one that ended last, see ``IssueStep``.
    case issueStep
    /// The question before a start for a workspace that is off.
    case confirmStart
}

/// The compact panel's own keys, and what each does on the page shown, in
/// the state the timer is in.
///
/// On the question before a start, Return or the keypad's Enter starts
/// anyway, Escape goes back, and every other key without ⌘, ⌃ or ⌥ does
/// nothing, so a number key starts nothing else. On the main page, Return
/// starts the planned block or break the page offers. On "Break for", and on
/// the custom block form while nothing runs, a key without ⌘, ⌃ or ⌥ is the
/// page's own, as ``BreakLengthKey`` and ``CustomBlockKey`` say.
///
/// Elsewhere Escape, with any modifier, goes back from the custom block form
/// and closes the panel on every other page. ⌘N opens the custom block form
/// while nothing runs and a workspace can start, outside every form, "Break
/// for" and the issue picker. ⌘O opens the window, and ⌘E, without ⇧, widens
/// and collapses the panel, on every page. In the wide panel, ⌘1 to ⌘9,
/// without ⇧, focus the session listed at that place.
///
/// With nothing running, B opens "Break for" while there is a store, and 1
/// to 9 start the workspace on that key, as they do on "Switch to". While a
/// block or a break runs, P pauses and resumes, B takes a break, + adds 15
/// minutes, S switches and E ends the block, each only where the state
/// offers it.
///
/// A key that acts does so once per press, and its repeats do nothing.
/// Escape's are the exception, so a held Escape goes back and then closes.
/// The keys of an open issue picker, of the form that says something of an
/// issue and ⌥⌘1 to ⌥⌘9 come before all of these, see
/// ``IssuePicker/press(_:isComposing:)``, ``IssueStep/press(_:isComposing:)``
/// and ``SessionList/issueKeyIntent(of:)``.
public struct PanelKeys: Equatable, Sendable {
    /// What a key asks of the panel.
    public enum Intent: Equatable, Sendable {
        /// Nothing: the panel does not use the key, which passes on.
        case passOn
        /// Nothing, and the key goes no further: a repeat of a key that
        /// acts, or a key the page keeps that offers nothing now.
        case nothing
        /// The key is "Break for"'s own, as ``BreakLengthKey`` says.
        case breakLengthKey
        /// The key is the custom block form's own, as ``CustomBlockKey`` says.
        case customBlockKey
        /// "Start anyway" on the question before a start.
        case startAnyway
        /// Back from the question before a start, with nothing started.
        case cancelStart
        /// Starts the planned block or break the main page offers.
        case startPlanned
        /// Shows `page`.
        case show(PanelPage)
        /// Closes the panel.
        case closePanel
        /// Opens the custom block form, from "Start a block anyway" when `anyway`.
        case openCustomBlock(anyway: Bool)
        /// Closes the panel and opens the window.
        case openWindow
        /// Widens or collapses the panel.
        case toggleExpanded
        /// Focuses the session ⌘`key` names, see ``SessionList/focusableRow(onKey:)``.
        case focusSession(key: Int)
        /// Starts the workspace at `position` in the list of workspaces, counted from 0.
        case quickStart(position: Int)
        /// Break: starts the planned break that is due, opens "Break for",
        /// or ends the break, whichever the state offers, see ``PanelBreak``.
        case takeBreak
        /// Takes `action`, which the state offers.
        case perform(QuickAction)
        /// Ends the running block.
        case endBlock
    }

    /// The page shown.
    public var page: PanelPage
    /// What the timer does, or `nil` while nothing runs.
    public var timerState: TimerState?
    /// Whether a store is open. Without one there is nothing to start.
    public var hasStore: Bool
    /// How many workspaces can start.
    public var workspaceCount: Int
    /// Whether the whole day is off, so the custom block form opens as
    /// "Start a block anyway", see ``DayOff/isQuiet``.
    public var isDayOffQuiet: Bool
    /// Whether the main page offers a planned block or break to start, see
    /// ``DuePlan/panelOffer(isRunning:hasWorkspaces:)``.
    public var offersPlan: Bool
    /// Whether the panel is wide, with the sessions beside the block.
    public var isExpanded: Bool

    /// The keys on `page`, with the timer in `timerState`, `nil` while
    /// nothing runs, as the other values say.
    public init(
        page: PanelPage = .main, timerState: TimerState? = nil, hasStore: Bool = true, workspaceCount: Int = 0,
        isDayOffQuiet: Bool = false, offersPlan: Bool = false, isExpanded: Bool = false,
    ) {
        self.page = page
        self.timerState = timerState
        self.hasStore = hasStore
        self.workspaceCount = workspaceCount
        self.isDayOffQuiet = isDayOffQuiet
        self.offersPlan = offersPlan
        self.isExpanded = isExpanded
    }

    /// What `key` asks of the panel.
    public func intent(of key: PressedKey) -> Intent {
        let modifiers = key.modifiers.intersection([.command, .control, .option])
        if modifiers.isEmpty, let intent = pageIntent(of: key) {
            return intent
        }
        if key.isEscape {
            return page == .customBlock ? .show(.main) : .closePanel
        }
        guard modifiers.isEmpty else {
            return modifiers == .command ? commandIntent(of: key) : .passOn
        }
        guard let state = timerState, page != .switching else {
            return idleIntent(of: key)
        }
        return quickActionIntent(of: key, in: state)
    }

    /// A key without ⌘, ⌃ or ⌥ that the page shown keeps, or `nil`.
    private func pageIntent(of key: PressedKey) -> Intent? {
        switch page {
        case .confirmStart:
            guard !key.isRepeat else { return .nothing }
            if key.isReturn {
                return .startAnyway
            }
            return key.isEscape ? .cancelStart : .nothing
        case .main where key.isReturn && offersPlan:
            return key.isRepeat ? .nothing : .startPlanned
        case .breakLength:
            return .breakLengthKey
        case .customBlock where timerState == nil:
            return .customBlockKey
        default:
            return nil
        }
    }

    /// A key with ⌘ alone among ⌘, ⌃ and ⌥.
    private func commandIntent(of key: PressedKey) -> Intent {
        switch key.charactersIgnoringModifiers.lowercased() {
        case "n":
            guard timerState == nil, ![.customBlock, .breakLength, .issue, .issueStep].contains(page),
                  workspaceCount > 0
            else { return .passOn }
            return key.isRepeat ? .nothing : .openCustomBlock(anyway: isDayOffQuiet)
        case "o":
            return key.isRepeat ? .nothing : .openWindow
        // With ⌘ alone, so not with ⇧ either.
        case "e" where !key.modifiers.contains(.shift):
            return key.isRepeat ? .nothing : .toggleExpanded
        default:
            guard isExpanded, !key.modifiers.contains(.shift), let number = Int(key.charactersIgnoringModifiers),
                  (1 ... SessionList.keyedRowCount).contains(number)
            else { return .passOn }
            return key.isRepeat ? .nothing : .focusSession(key: number)
        }
    }

    /// A key without ⌘, ⌃ or ⌥ while nothing runs, or on "Switch to": B
    /// with nothing running, and 1 to 9 in a list of workspaces.
    private func idleIntent(of key: PressedKey) -> Intent {
        if timerState == nil, hasStore, key.characters.lowercased() == "b" {
            return key.isRepeat ? .nothing : .show(.breakLength)
        }
        guard let number = Int(key.characters), let position = WorkspaceRoster.quickStartPosition(ofKey: number),
              position < workspaceCount
        else { return .passOn }
        return key.isRepeat ? .nothing : .quickStart(position: position)
    }

    /// P, B, +, S and E, without ⌘, ⌃ or ⌥, while a block or a break runs
    /// in `state`. One the state does not offer does nothing.
    private func quickActionIntent(of key: PressedKey, in state: TimerState) -> Intent {
        let typed = key.characters.lowercased()
        guard ["p", "b", "+", "s", "e"].contains(typed) else { return .passOn }
        guard !key.isRepeat else { return .nothing }
        switch typed {
        case "p": return QuickAction.pauseOrResume.isAvailable(in: state) ? .perform(.pauseOrResume) : .nothing
        case "b": return .takeBreak
        case "+": return QuickAction.extend.isAvailable(in: state) ? .perform(.extend) : .nothing
        case "s": return workspaceCount > 0 ? .show(.switching) : .nothing
        default: return state.hasBlock ? .endBlock : .nothing
        }
    }
}
