import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The timer's state for the menu bar item and the panel, renewed exactly
/// when what they show changes, and the one way the interface acts on the timer.
///
/// Each tick settles the timer engine, so a block whose time is up closes and
/// the item returns to the outline dot. The item and the panel read the same
/// settled state. Beside the engine it keeps the latest break with nothing
/// running (``IdleBreak``), the last break length and the last break notes,
/// which no store holds. While the panel is open the countdown ticks every
/// second, and otherwise only as often as the item needs. A `TimelineView` in
/// a menu bar label kept the main thread busy updating the item from launch
/// on, so the countdown ticks on a timer instead.
@MainActor
@Observable
final class Countdown {
    private(set) var label = MenuBarLabel.idle(untracked: nil) {
        didSet {
            if label != oldValue {
                onLabelChange?(label)
            }
        }
    }

    /// What the panel shows, or `nil` when nothing runs or there is no store.
    private(set) var panel: CompactPanel?

    /// The break length the "Break for" list preselects: the last one used,
    /// or the engine's default when none was, in minutes.
    var breakMinutes: Int {
        lastBreakMinutes ?? TimerEngine.defaultBreakMinutes
    }

    /// The last break length used, one "Break for" offers, in minutes, or
    /// `nil` when none was. The day plan's new break opens with it.
    private(set) var lastBreakMinutes: Int?

    /// The notes of the last breaks started with one, newest first, which
    /// "Break for" offers as quick picks, see ``BreakNote/recent(_:adding:)``.
    private(set) var recentBreakNotes: [String]

    /// The workspaces to start or switch to, in their order. Empty without a store.
    ///
    /// Stored and renewed on every refresh, so the panel follows a new order
    /// or an archived workspace from Settings each time it opens.
    private(set) var workspaces: [Workspace] = []

    /// The presets a custom block can follow, in their order. Empty without a store.
    ///
    /// Names, not models: a preset can be removed in Settings while a closed
    /// panel still holds the form, and a removed model must not be read.
    private(set) var presets: [PresetName] = []

    /// Today's tracked time, such as `0:10`, or `nil` without a store.
    private(set) var trackedToday: String?

    /// Today's tracked time per workspace, while the panel is open.
    private(set) var totals: [DayLog.Total] = []

    /// Today's time off at the latest refresh: which workspaces are off, and
    /// whether the day is quiet, when the menu bar says "Off". Nothing is off
    /// without a store, and only days off by hand without ``calendars``.
    private(set) var dayOff = DayOff()

    /// Today's plan at the latest refresh, which the panel and the command bar
    /// offer and the alerts announce, or `nil` without a store.
    private(set) var plan: DuePlan?

    /// The moment of the latest refresh, at least once a minute, and every
    /// second while a block or a break counts down in the open panel: the
    /// time the panel's meeting lines are read at.
    private(set) var now: Date

    /// Whether the timer refused the latest step taken on it, such as Pause after the block ran out.
    @ObservationIgnored private(set) var lastStepFailed = false

    /// Whether the panel is open. While it is, the countdown ticks every second.
    var isPanelOpen = false {
        didSet {
            if isPanelOpen != oldValue {
                reschedule()
            }
        }
    }

    /// Called with the new label each time it changes.
    @ObservationIgnored var onLabelChange: ((MenuBarLabel) -> Void)?
    /// Called at each tick of the item's redraw: at least once a minute while there is a store.
    @ObservationIgnored var onTick: (() -> Void)?
    /// Asks for the permission to notify: ``alerts``, or nothing without them, as while
    /// frozen. A test replaces it to see whether a start asks.
    @ObservationIgnored var askPermission: () -> Void

    /// The sounds and the notifications, or `nil` when the countdown is frozen.
    let alerts: AlertCenter?
    /// The question about time away, or `nil` without a store.
    let away: AwayQuestion?
    /// The question about a meeting that ended while a block worked, kept in memory.
    var meetingQuestion: MeetingQuestion
    /// What the plan starts by itself, as the setting "Start planned blocks" says, and its Undo.
    let planStarts: PlanStarts

    let context: ModelContext?
    /// The Mac's calendars, whose Out of office entries make a workspace
    /// off, or `nil` without them.
    let calendars: CalendarConnection?
    /// The working day's hours, kept in ``defaults``, during which a
    /// workspace is off all day. Today plans the day in them too.
    let workingHours: WorkingHoursSetting
    private let appStart: Date
    private let fixedTime: Date?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var defaultsObserver: (any NSObjectProtocol)?
    /// What the last settle reported, and when. `nil` after a user's action,
    /// so only what runs out by itself plays a sound.
    @ObservationIgnored var settled: Settled?
    /// The latest break with nothing running, still running or finished, or
    /// `nil`. A finished one keeps the end it really had, where untracked time
    /// starts. The views read it through ``panel`` and ``label``.
    @ObservationIgnored private(set) var idleBreak: IdleBreak?
    /// Where the break with nothing running, the last break length and
    /// notes are kept across launches, or `nil` to keep them in memory only.
    let defaults: UserDefaults?
    /// Whether a refresh is under way. Saving to the defaults posts a change,
    /// which would otherwise refresh again inside it.
    @ObservationIgnored private var isRefreshing = false
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "countdown")

    /// A countdown over the store in `container`, or the outline dot alone
    /// when there is no store. With `fixedTime` it is computed for that
    /// instant, acts at that instant, never ticks and gives no alerts.
    ///
    /// `defaults` keeps the latest break with nothing running, the last
    /// break length, the last break notes and the working hours across
    /// launches. Without it, as for the sample data, they stay in memory and
    /// start from `idleBreak`, the default length, `breakNotes` and 9:00 to 17:00.
    ///
    /// The question about time away follows `awaySettings`, and notices time
    /// away through `idleTime` unless the countdown is frozen. `timeAway` and
    /// `meetingQuestion` wait from the start, as in a scenario. Each new read
    /// of today's meetings in `calendars`, and each change of the working
    /// hours, refreshes it, so the day off follows. `planStarts` starts
    /// planned items by themselves, as its setting says.
    init(
        container: ModelContainer?,
        fixedTime: Date?,
        calendars: CalendarConnection? = nil,
        alerts: AlertCenter? = nil,
        defaults: UserDefaults? = nil,
        idleBreak: IdleBreak? = nil,
        breakNotes: [String] = [],
        awaySettings: AwaySettings = AwaySettings(defaults: nil),
        idleTime: (any IdleTimeReading)? = nil,
        timeAway: TimeAway? = nil,
        meetingQuestion: MeetingQuestion? = nil,
        planStarts: PlanStarts = PlanStarts(),
    ) {
        context = container?.mainContext
        self.fixedTime = fixedTime
        self.calendars = calendars
        self.planStarts = planStarts
        workingHours = WorkingHoursSetting(defaults: defaults)
        let alerts = fixedTime == nil ? alerts : nil
        self.alerts = alerts
        askPermission = { alerts?.askPermissionIfUndetermined() }
        self.defaults = defaults
        away = container.map {
            AwayQuestion(
                context: $0.mainContext, settings: awaySettings, alerts: alerts,
                idleTime: fixedTime == nil ? idleTime : nil, timeAway: timeAway,
            )
        }
        lastBreakMinutes = (defaults?.integer(forKey: Self.breakMinutesKey))
            .flatMap { TimerEngine.breakLengthChoices.contains($0) ? $0 : nil }
        // With defaults, only what they keep, even none.
        self.idleBreak = defaults.map { Self.storedIdleBreak(in: $0) } ?? idleBreak
        recentBreakNotes = defaults.map { Self.storedBreakNotes(in: $0) } ?? BreakNote.recent(readBack: breakNotes)
        appStart = fixedTime ?? .now
        now = appStart
        self.meetingQuestion = meetingQuestion ?? MeetingQuestion(askedAfter: appStart)
        followPlanStarts()
        let next = refreshStartingPlan(at: appStart)
        followChanges()
        alerts?.onStartPlanned = { [weak self] in self?.start(fromAlertOf: $0) }
        guard fixedTime == nil, context != nil else { return }

        let timer = Timer(fire: next, interval: MenuBarLabel.untrackedThreshold, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // The timer's clock stops while the Mac sleeps, so every tick sets the next from the wall clock.
                self?.reschedule()
                self?.onTick?()
            }
        }
        // Common modes, so it keeps ticking while a menu is open. The
        // countdown lives as long as the app, so the timer is never invalidated.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reschedule()
            }
        }
        // A switch changed in Settings replans the notifications at once.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reschedule()
            }
        }
    }

    /// The timer's state, `.idle` when nothing runs or there is no store.
    var state: TimerState {
        panel?.state ?? .idle
    }

    /// Whether a store is open. Without one there is nothing to start.
    var hasStore: Bool {
        context != nil
    }

    /// Takes `action` now, on the running block or the break with nothing running.
    /// Only +15 leaves the question about time away waiting.
    func perform(_ action: QuickAction) {
        act("take a quick action", keepsTimeAway: action == .extend) { engine, now in
            try changeBreak(with: engine, at: now) { try action.perform(with: engine, idleBreak: &$0, at: now) }
        }
    }

    /// Starts a break of `minutes` with `note` now, inside the running block
    /// or with nothing running, and remembers the length for next time when
    /// "Break for" offers it, and a note that is not empty among the last ones.
    func startBreak(minutes: Int, note: String = "") {
        act("start a break") { engine, now in
            try changeBreak(with: engine, at: now) {
                try QuickAction.startBreak(minutes: minutes, note: note, with: engine, idleBreak: &$0, at: now)
            }
            // Only a break that started moves the preselection, and only to a row of "Break for".
            if TimerEngine.breakLengthChoices.contains(minutes) {
                lastBreakMinutes = minutes
            }
            recentBreakNotes = BreakNote.recent(recentBreakNotes, adding: note)
        }
        // Its end is announced too, so a break asks as a block's start does.
        askPermissionInPanel()
    }

    /// Takes the planned break that is due now, of `minutes`. It leaves the
    /// remembered length alone, because he did not choose this one.
    func startPlannedBreak(minutes: Int) {
        act("take a planned break") { try $0.startBreak(minutes: minutes, at: $1) }
        askPermissionInPanel()
    }

    /// Starts the planned `plannedBreak` now, through
    /// ``TimerEngine/start(plannedBreak:at:)``: whatever runs ends first, and a
    /// break with nothing running of its planned length and with its note
    /// starts, counted from now. A break removed from the plan is refused,
    /// which ``lastStepFailed`` then says. It leaves the remembered length
    /// alone, and remembers a note that is not empty among the last ones.
    func start(plannedBreak: TimeBlock) {
        act("take a break from the plan") { engine, now in
            try changeBreak(with: engine, at: now) { $0 = try engine.start(plannedBreak: plannedBreak, at: now) }
            recentBreakNotes = BreakNote.recent(recentBreakNotes, adding: plannedBreak.note)
        }
        askPermissionInPanel()
    }

    /// Starts a block for `workspace` now at its default length and rhythm.
    /// Whatever runs ends first, so this also switches, and it ends a break
    /// with nothing running, silently.
    func start(_ workspace: Workspace) {
        startBlock { try $0.start(workspace, at: $1) }
    }

    func startBlock(_ body: (TimerEngine, Date) throws -> Void) {
        act("start a block", body)
        // Its end is announced, so its start asks, never the launch.
        askPermissionInPanel()
    }

    /// Asks for the permission to notify only while the panel is open, whose line gives the reason,
    /// and not after a failed start, which announces nothing. A later start in the panel asks then.
    private func askPermissionInPanel() {
        guard isPanelOpen, !lastStepFailed else { return }
        askPermission()
    }

    /// Settles now, starts what the plan starts by itself, updates what the
    /// item and the panel show, and sets the next tick.
    func reschedule() {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let next = refreshStartingPlan(at: fixedTime ?? .now)
        timer?.fireDate = next
    }

    /// Passes the break with nothing running at `now`, or `nil`, to `change`.
    /// One that stops running there is kept as finished.
    func changeBreak(
        with engine: TimerEngine,
        at now: Date,
        _ change: (inout IdleBreak?) throws -> Void,
    ) throws {
        var running = try idleBreak?.running(beside: engine.settle(at: now), at: now)
        try change(&running)
        idleBreak = running ?? idleBreak?.ended(at: now)
    }

    /// Takes a step on the timer. Unless `keepsTimeAway`, one that succeeds
    /// drops the question about time away, which then counts as worked. One
    /// that ends what ran by hand, not a run-out just before it, keeps what is due from starting by itself.
    func act(_ what: String, keepsTimeAway: Bool = false, _ body: (TimerEngine, Date) throws -> Void) {
        guard let context else { return }
        let now = fixedTime ?? .now
        settleRunOut(at: now)
        do {
            try body(TimerEngine(context: context), now)
            lastStepFailed = false
            if !keepsTimeAway {
                away?.drop()
            }
        } catch {
            lastStepFailed = true
            log.error("Could not \(what): \(error.localizedDescription)")
        }
        noteStep(at: now)
        settled = nil
        reschedule()
    }

    /// Settles the timer at `now`, updates ``label`` and ``panel``, and returns when to refresh next.
    @discardableResult
    func refresh(at now: Date) -> Date {
        self.now = now
        guard let context else {
            label = .idle(untracked: nil)
            panel = nil
            workspaces = []
            presets = []
            trackedToday = nil
            totals = []
            return now.addingTimeInterval(MenuBarLabel.untrackedThreshold)
        }
        do {
            let engine = TimerEngine(context: context)
            let blockStatus = try engine.settle(at: now)
            // Before anything is shown, so a damaged break never is.
            let running = idleBreak?.running(beside: blockStatus, at: now)
            idleBreak = running ?? idleBreak?.ended(at: now)
            let status = running?.status(at: now) ?? blockStatus
            let since = try MenuBarLabel.untrackedStart(
                in: context, appStart: appStart, now: now, calendar: .current, idleBreak: idleBreak,
            )
            let block = try engine.runningBlock()
            let rhythm = try engine.rhythm(at: now)
            (dayOff, plan) = try readDay(in: context, at: now)
            announce(status, rhythm: rhythm, block: block, at: now)
            // A quiet day asks nothing about time away, as with nothing running.
            away?.follow(dayOff.isQuiet ? .idle : status.state)
            label = MenuBarLabel(
                status: status, workspace: block?.workspace, untrackedSince: since, at: now, isDayOff: dayOff.isQuiet,
            )
            // Read once, for the tracked time and the totals alike.
            let today = try DayLog(day: now, in: context, now: now, calendar: .current)
            panel = running.map { CompactPanel(idleBreak: $0, at: now, tracked: today.total) }
                ?? CompactPanel(status: status, block: block, rhythm: rhythm, tracked: today.total)
            trackedToday = MenuBarLabel.hoursAndMinutes(today.total)
            workspaces = try WorkspaceRoster(context: context).activeWorkspaces()
            totals = isPanelOpen ? today.totals(including: workspaces) : []
            presets = try PresetRoster(context: context).presets().map(PresetName.init)
            saveBreaks()
            let redraw = MenuBarLabel.nextRedraw(status: status, rhythm: rhythm, untrackedSince: since, after: now)
            let tick = isPanelOpen ? CompactPanel.nextRedraw(status: status, after: now) : nil
            // Also when a planned block starts, ends or is announced, so its sound comes on time, when the
            // length its start gives changes, so the offers show what a start gives, and for the plan's starts.
            return [redraw, tick, plan?.nextChange(after: now), planStarts.nextCheck].compactMap(\.self).min() ?? redraw
        } catch {
            log.error("The timer could not be read: \(error.localizedDescription)")
            settled = nil
            label = .idle(untracked: nil)
            (dayOff, plan) = (DayOff(), nil)
            panel = nil
            workspaces = []
            presets = []
            trackedToday = nil
            totals = []
            return now.addingTimeInterval(60)
        }
    }
}
