import Foundation

/// Something typed into the command bar, before the timer's state decides
/// what it does. See ``results(in:dueBreakMinutes:lastBreakMinutes:dayOff:)``.
public enum BarCommand: Equatable {
    /// Start a block for the workspace, of `minutes`, or of its default length
    /// when `nil`, with its default rhythm, on `issue` when a key was typed
    /// after the length. While a block runs it switches.
    case start(Workspace, minutes: Int?, issue: BarIssue? = nil)
    /// Pause, or Resume while paused, as P in the panel.
    case pause
    /// Resume the paused block.
    case resume
    /// A break of `minutes`. When `nil`, as Return in "Break for": the planned
    /// break that is due, otherwise one of the last length used, and on a
    /// break it ends the break.
    case takeBreak(minutes: Int?)
    /// Add ``TimerEngine/defaultExtendMinutes``, as +15 in the panel.
    case extend
    /// End the running block.
    case end

    /// The words that name a command, each matched by its beginning.
    private static var words: [(word: String, command: Self)] {
        [("pause", .pause), ("resume", .resume), ("break", .takeBreak(minutes: nil)), ("end", .end)]
    }

    /// What `text` asks for, the timer's commands first, then one start per
    /// matching workspace among `workspaces`, in their order. Empty for an
    /// empty text and when nothing matches. `off` is read on its own, see
    /// ``dayOffResults(for:in:dayOff:)``.
    ///
    /// A command word matches by its beginning, without regard to case, so
    /// `p` already offers Pause. `break` takes a length after it, as in
    /// `break 10`, and `+15` adds 15 minutes. A workspace matches when its
    /// name begins with what was typed before the length, without regard to
    /// case, as `ac 2h` for Acme. An archived workspace never matches. A
    /// length is read by ``minutes(in:)``. An issue's key may follow the
    /// length, as ``BarIssue`` says, once some workspace has a tracked Jira
    /// project. Without one, keys are not read at all.
    public static func commands(for text: String, in workspaces: [Workspace]) -> [Self] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { return [] }
        return timerCommands(first: first, rest: Array(words.dropFirst())) + starts(words, in: workspaces)
    }

    /// The command bar's rows for a day off by hand, today only, which come
    /// before the rows of ``commands(for:in:)``. Only the command bar reads
    /// them, so a command from outside never takes a day off.
    ///
    /// The whole word `off` gives one row for every workspace, and `off` with
    /// the beginning of a workspace's name, as `off gl`, one row for each
    /// active workspace among `workspaces` whose name begins with it, without
    /// regard to case. A row takes the day off, or takes it back when that
    /// day off by hand exists, as `dayOff` reads today. A workspace that is
    /// off all day for another reason gets the taking back, refused with the
    /// reason. Empty for any other text.
    public static func dayOffResults(for text: String, in workspaces: [Workspace], dayOff: DayOff) -> [BarResult] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace)
        guard words.first == "off" else { return [] }
        let name = words.dropFirst().joined(separator: " ")
        guard !name.isEmpty else { return [dayOff.dayOffResult(for: nil)] }
        return workspaces.filter { workspace in
            let shown = workspace.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return !workspace.isArchived && shown.range(of: name, options: [.anchored, .caseInsensitive]) != nil
        }.map { dayOff.dayOffResult(for: $0) }
    }

    /// The command bar's row for the day plan, which comes before the rows of
    /// ``commands(for:in:)``. Only the command bar reads it, so a command from
    /// outside never starts a planned block.
    ///
    /// With nothing typed, the planned block that is due in `plan`, except on
    /// a quiet day, see ``DayOff/isQuiet``. The word `next` alone, matched by
    /// its beginning without regard to case, as `n`: the block due, else the
    /// next of today, see ``DuePlan/offered``. Its start asks once first while
    /// its workspace is off in `dayOff`, as a start for a workspace does.
    /// Empty for any other text, and with nothing to offer.
    public static func planResults(for text: String, plan: DuePlan?, dayOff: DayOff) -> [BarResult] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace)
        let block: TimeBlock? = switch words.count {
        case 0: plan.flatMap { $0.dayOff.isQuiet ? nil : $0.plan.due }
        case 1 where "next".hasPrefix(words[0]): plan?.offered
        default: nil
        }
        guard let block, let workspace = block.workspace else { return [] }
        return [BarResult(.startPlanned(block), timeOff: timeOff(of: workspace, in: dayOff))]
    }

    /// `pause`, `resume`, `break`, `break 10`, `end` and `+15`, from the first
    /// typed word and the words after it.
    private static func timerCommands(first: String, rest: [String]) -> [Self] {
        if first.hasPrefix("+") {
            let amount = String(first.dropFirst()) + rest.joined()
            // A bare `+` already offers it, as a letter offers its word.
            return amount.isEmpty || minutes(in: amount) == TimerEngine.defaultExtendMinutes ? [.extend] : []
        }
        if rest.isEmpty {
            return words.filter { $0.word.hasPrefix(first) }.map(\.command)
        }
        if "break".hasPrefix(first), let minutes = length(of: rest) {
            return [.takeBreak(minutes: minutes)]
        }
        return []
    }

    /// One start per active workspace whose name begins with the typed name.
    ///
    /// The length is the last word, or the last two as in `1h 30m`, and the
    /// words before it name the workspace. Without a length the whole text
    /// names it. A key may come last, as ``BarReading/all(of:readingKeys:)``
    /// says. Each workspace takes the first reading that fits it, see
    /// ``BarReading/start(of:named:)``, the one with the longest name first.
    /// The starts come in the order of their readings, so the workspaces the
    /// whole text names come first, then the longest name first, each reading
    /// in Settings order. So `acme 2` offers "Acme 2" at its default length
    /// before Acme for 2 minutes, and `acme 2 25` offers Acme 2 for 25 minutes
    /// before Acme for 2 minutes on a key.
    private static func starts(_ words: [String], in workspaces: [Workspace]) -> [Self] {
        let active = workspaces.filter { !$0.isArchived }
        let readings = BarReading.all(of: words, readingKeys: active.contains { !$0.trackedJiraProjects.isEmpty })
        let matches = active.compactMap { workspace -> (reading: Int, start: Self)? in
            let name = workspace.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return readings.indices.lazy.compactMap { index in
                readings[index].start(of: workspace, named: name).map { (index, $0) }
            }.first
        }
        // The offset is the Settings order, so the order is the same however the sort treats ties.
        return matches.enumerated()
            .sorted { ($0.element.reading, $0.offset) < ($1.element.reading, $1.offset) }
            .map(\.element.start)
    }

    /// The minutes in one or two typed words, or `nil`.
    ///
    /// Two words are one length only as hours then minutes (`1h 30m`, `1h 30`)
    /// or as a number then its unit (`90 min`). So `2 1h` and `1 30` are not
    /// one length, and a name that ends in a number, such as "Acme 2", keeps it.
    static func length(of words: [String]) -> Int? {
        let hours = /\d+h/.asciiOnlyDigits(), minutes = /\d+(?:m|min)?/.asciiOnlyDigits()
        switch words.count {
        case 1:
            return Self.minutes(in: words[0])
        case 2 where words[0].wholeMatch(of: hours) != nil && words[1].wholeMatch(of: minutes) != nil,
             2 where Int(words[0]) != nil && ["m", "min"].contains(words[1]):
            return Self.minutes(in: words.joined())
        default:
            return nil
        }
    }

    /// The minutes a typed length names, or `nil` when it names none or zero.
    ///
    /// The forms are minutes (`90`, `90m`, `90min`), hours (`2h`), both
    /// (`1h30`, `1h30m`) and hours and minutes with a colon (`1:30`), without
    /// regard to case. A length that does not fit in an `Int` names none.
    public static func minutes(in text: String) -> Int? {
        // ASCII only, or `\d` would also take digits from other scripts.
        let clock = /(\d+):([0-5]\d)/.asciiOnlyDigits()
        let units = /(?:(\d+)h)?(?:(\d+)(?:m|min)?)?/.asciiOnlyDigits()
        let text = text.lowercased()
        let parts: (hours: Substring?, minutes: Substring?)
        if let match = text.wholeMatch(of: clock) {
            parts = (match.output.1, match.output.2)
        } else if let match = text.wholeMatch(of: units) {
            parts = (match.output.1, match.output.2)
        } else {
            return nil
        }
        guard parts.hours != nil || parts.minutes != nil,
              let hours = Int(parts.hours ?? "0"), let minutes = Int(parts.minutes ?? "0")
        else { return nil }
        let (inHours, overflow) = hours.multipliedReportingOverflow(by: 60)
        let (total, sumOverflow) = inHours.addingReportingOverflow(minutes)
        guard !overflow, !sumOverflow, total > 0 else { return nil }
        return total
    }

    /// What this command does in `state`, or why it cannot.
    ///
    /// `dueBreakMinutes` is the planned break that is due while working, see
    /// ``CompactPanel/dueBreakMinutes``, and `lastBreakMinutes` the last
    /// break length used. The rules are the panel's: a break cannot start
    /// while paused or on a break, a break with nothing running is at most
    /// ``IdleBreak/maximumLength``, and on a break with no block there is
    /// nothing to pause or end. A typed length for a block is at most
    /// ``IdleBreak/maximumLength`` too. A start on a refused key is refused
    /// with the key's reason, unless its length is refused, which says why first.
    ///
    /// With `dayOff`, a start for a workspace that is off asks once first,
    /// as ``BarResult/timeOff`` says. Without it nothing is off.
    public func result(
        in state: TimerState, dueBreakMinutes: Int?, lastBreakMinutes: Int, dayOff: DayOff? = nil,
    ) -> BarResult {
        switch self {
        case let .start(workspace, minutes, issue):
            Self.start(workspace, minutes: minutes, issue: issue, dayOff: dayOff)
        case .pause: Self.pause(in: state)
        case .resume: Self.resume(in: state)
        case let .takeBreak(minutes?): Self.startBreak(minutes: minutes, in: state)
        case .takeBreak(nil): Self.takeBreak(in: state, due: dueBreakMinutes, last: lastBreakMinutes)
        case .extend: BarResult(.extend, refusal: state == .idle ? .nothingRunning : nil)
        case .end: Self.end(in: state)
        }
    }

    /// The rows this command gives in `state`: its own, as
    /// ``result(in:dueBreakMinutes:lastBreakMinutes:dayOff:)`` says, and right after
    /// a start on a typed key, fitting or refused, the same start without the
    /// issue and without a project, which ⌘ Return takes. That row is
    /// refused only when the length is.
    public func results(
        in state: TimerState, dueBreakMinutes: Int?, lastBreakMinutes: Int, dayOff: DayOff? = nil,
    ) -> [BarResult] {
        let own = result(
            in: state, dueBreakMinutes: dueBreakMinutes, lastBreakMinutes: lastBreakMinutes, dayOff: dayOff,
        )
        guard case let .start(workspace, minutes, _?) = self else { return [own] }
        return [own, Self.startWithoutIssue(workspace, minutes: minutes, dayOff: dayOff)]
    }

    /// How `workspace` is off in `dayOff`, when a start for it asks first, or `nil`.
    static func timeOff(of workspace: Workspace, in dayOff: DayOff?) -> WorkspaceOff? {
        dayOff?.off(workspace.id).flatMap { $0.asksBeforeStart ? $0 : nil }
    }

    /// The row ⌘ Return takes among `results`, as
    /// ``results(in:dueBreakMinutes:lastBreakMinutes:dayOff:)`` and
    /// ``addingTaskStarts(for:in:to:dayOff:)`` give them, with the row at
    /// `selection` selected.
    ///
    /// On a start on a typed key, fitting or refused, or on an own task, it
    /// is the same start without the issue, which follows the starts of the
    /// same workspace and length on an issue. On any other row it is
    /// `selection`, as Return takes.
    public static func commandReturnRow(in results: [BarResult], selected selection: Int) -> Int {
        guard results.indices.contains(selection), case let .start(workspace, minutes, _?) = results[selection].action
        else { return selection }
        for index in results.indices.dropFirst(selection + 1) {
            switch results[index].action {
            case .startWithoutIssue(workspace, minutes): return index
            case .start(workspace, minutes, _?): continue
            default: return selection
            }
        }
        return selection
    }

    /// ``BarRefusal/blockTooLong`` for a typed length longer than a day, the
    /// same day a break with nothing running may last. A default length is never refused.
    static func refusal(ofLength minutes: Int?) -> BarRefusal? {
        minutes.map { TimeInterval($0) * 60 > IdleBreak.maximumLength } == true ? .blockTooLong : nil
    }

    private static func pause(in state: TimerState) -> BarResult {
        switch state {
        case .paused: BarResult(.resume)
        case .working, .onBreak: BarResult(.pause)
        case .idle: BarResult(.pause, refusal: .nothingRunning)
        case .idleBreak: BarResult(.pause, refusal: .noBlock)
        }
    }

    private static func resume(in state: TimerState) -> BarResult {
        switch state {
        case .paused: BarResult(.resume)
        case .idle: BarResult(.resume, refusal: .nothingRunning)
        default: BarResult(.resume, refusal: .notPaused)
        }
    }

    private static func end(in state: TimerState) -> BarResult {
        switch state {
        case .idle: BarResult(.endBlock, refusal: .nothingRunning)
        case .idleBreak: BarResult(.endBlock, refusal: .noBlock)
        default: BarResult(.endBlock)
        }
    }

    private static func takeBreak(in state: TimerState, due: Int?, last: Int) -> BarResult {
        if state.isBreak {
            return BarResult(.endBreak)
        }
        if state == .working, let due {
            return BarResult(.plannedBreak(minutes: due))
        }
        return startBreak(minutes: last, in: state)
    }

    private static func startBreak(minutes: Int, in state: TimerState) -> BarResult {
        let refusal: BarRefusal? = switch state {
        case .paused: .paused
        case .onBreak, .idleBreak: .onBreak
        case .idle where TimeInterval(minutes) * 60 > IdleBreak.maximumLength: .tooLong
        default: nil
        }
        return BarResult(.startBreak(minutes: minutes), refusal: refusal)
    }
}

/// What a command in the command bar does, with its lengths filled in.
public enum BarAction: Equatable {
    /// Start a block for the workspace, of `minutes`, or switch to it, on
    /// `issue` and its project when it fits one.
    case start(Workspace, minutes: Int, issue: BarIssue? = nil)
    /// The same start as the rows before, which name a typed key or an own
    /// task, without the issue and without a project.
    case startWithoutIssue(Workspace, minutes: Int)
    /// Pause the block, which on a break ends the break.
    case pause
    /// Resume the paused block.
    case resume
    /// Start a break of `minutes`, inside the block or with nothing running.
    case startBreak(minutes: Int)
    /// Start the planned break that is due, of `minutes`.
    case plannedBreak(minutes: Int)
    /// End the break, with or without a block.
    case endBreak
    /// Add ``TimerEngine/defaultExtendMinutes`` to the block or the break.
    case extend
    /// End the running block.
    case endBlock
    /// Take today off by hand for the workspace, or for every workspace with `nil`.
    case takeDayOff(Workspace?)
    /// Take back today's day off by hand of the workspace, or the one of
    /// every workspace with `nil`.
    case takeBackDayOff(Workspace?)
    /// Start the planned block, as ``TimerEngine/start(planned:at:)`` does,
    /// ending whatever runs.
    case startPlanned(TimeBlock)
}

/// Why the command bar cannot take an action in the timer's state now.
public enum BarRefusal: Equatable, Sendable {
    /// Nothing runs, so there is nothing to pause, resume, extend or end.
    case nothingRunning
    /// The block is paused, so a break cannot start: resume first.
    case paused
    /// Resume while the block is not paused.
    case notPaused
    /// A break already runs.
    case onBreak
    /// A break with no block runs, so there is no block to pause or end.
    case noBlock
    /// A break with nothing running would be longer than ``IdleBreak/maximumLength``.
    case tooLong
    /// A block of the typed length would be longer than ``IdleBreak/maximumLength``, a day.
    case blockTooLong
    /// No tracked Jira project of the workspace has `prefix`, a typed key's
    /// part before its dash, as its scope.
    case noProject(prefix: String)
    /// Two or more tracked Jira projects of the workspace have `prefix` as their scope.
    case severalProjects(prefix: String)
    /// A number was typed as the key, and the workspace has no tracked Jira project.
    case noJiraProject
    /// A number was typed as the key, and the workspace has several tracked
    /// Jira projects, so only a whole key says which.
    case severalJiraProjects
    /// A number was typed as the key, and the workspace's one tracked Jira
    /// project, named `project`, has no scope to put before it.
    case noScope(project: String)
    /// The number of an open issue was typed, `key`, and no tracked project
    /// of the workspace takes its issues from where it is.
    case noProjectForIssue(key: String)
    /// Two or more tracked projects of the workspace take their issues from
    /// where the open issue `key` is.
    case severalProjectsForIssue(key: String)
    /// The workspace is off all day by an Out of office entry, which only
    /// the calendar takes back.
    case offInCalendar
    /// Every workspace has today off by hand, which only `off` alone takes back.
    case offForEveryWorkspace
}

/// One row of the command bar: an action and, when it cannot be taken, why.
public struct BarResult: Equatable {
    /// What the row does.
    public let action: BarAction
    /// Why it cannot be taken now, or `nil` when it can.
    public let refusal: BarRefusal?
    /// How the workspace of a start is off, when the start asks once before
    /// it is taken, or `nil` when it does not ask. The bar says why on the
    /// row's small line and takes it on a second Return. Taken, it marks the
    /// time off worked anyway, see ``DayOff/marksWorkedAnyway(byStarting:)``.
    public let timeOff: WorkspaceOff?

    /// A row for `action`, refused for `refusal` when one is given, and
    /// asking first while its workspace is off as `timeOff` says.
    public init(_ action: BarAction, refusal: BarRefusal? = nil, timeOff: WorkspaceOff? = nil) {
        self.action = action
        self.refusal = refusal
        self.timeOff = timeOff
    }
}
