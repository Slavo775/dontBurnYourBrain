import Foundation

/// One of the moments the app announces with a sound and a notification:
/// four of the timer's, one of the day plan's, which ``DuePlan`` finds, and
/// two of the agent sessions', which ``SessionChange`` finds.
public enum AlertKind: String, CaseIterable, Sendable {
    /// A block ran to its planned end.
    case blockEnd
    /// A break ran to its planned end, and work goes on, or the block waits
    /// for Resume, or, after a break with no block, nothing runs.
    case breakEnd
    /// A focus interval ended while working, so a planned break is due.
    case focusEnd
    /// A block has ``warningLead`` left.
    case warning
    /// A planned block became due, see ``DuePlan/announcements``. Planned
    /// with one notification per block, see ``DueBlockAlert``.
    case plannedBlockDue
    /// An agent session started waiting for the user. Never planned: it shows at once.
    case sessionWaiting
    /// An agent session's turn finished. Never planned: it shows at once.
    case sessionFinished

    /// How long before a block's end the warning comes.
    public static let warningLead: TimeInterval = 5 * 60
    /// The longest a sound may come after its moment. A later one, such as
    /// after the Mac woke from sleep, is left out, because it would only confuse.
    public static let maximumSoundDelay: TimeInterval = 60

    /// The alert whose moment passed by itself between two settles, or `nil`.
    ///
    /// `previous` is the status settled at `then`, and `rhythm` where its block
    /// stood in its rhythm there, if it has one. `current` is the status
    /// settled at `now`, with no action of the user in between, so a block
    /// paused there was paused by its rhythm, when a break ended. A block that
    /// ran out wins over a break that ended at the same time, both over a
    /// focus interval that ended, and all three over the warning. A block
    /// paused at `then` never runs out, so it has none. A break with no block
    /// that ran out gives the break's end. A moment more than
    /// ``maximumSoundDelay`` before `now` gives none.
    public static func due(
        from previous: TimerStatus,
        rhythm: FocusRhythm? = nil,
        at then: Date,
        to current: TimerStatus,
        at now: Date,
    ) -> Self? {
        let earliest = max(then, now.addingTimeInterval(-maximumSoundDelay))
        func passed(_ moment: Date) -> Bool {
            moment > earliest && moment <= now
        }
        if previous.state == .idleBreak, let left = previous.breakTimeLeft {
            return passed(then.addingTimeInterval(left)) && current.state == .idle ? .breakEnd : nil
        }
        guard previous.state == .working || previous.state == .onBreak, let end = previous.plannedEnd else {
            return nil
        }
        if passed(end), current.state == .idle {
            return .blockEnd
        }
        if previous.state == .onBreak, let left = previous.breakTimeLeft {
            let breakEnd = then.addingTimeInterval(left)
            if breakEnd < end, passed(breakEnd), current.state == .working || current.state == .paused {
                return .breakEnd
            }
        }
        if let rhythm, current.state == .working, rhythm.comingBreaks.contains(where: { passed($0.start) }) {
            return .focusEnd
        }
        // A block its rhythm paused ends later, so its warning comes later too.
        if passed(end.addingTimeInterval(-warningLead)), current.state == .working || current.state == .onBreak {
            return .warning
        }
        return nil
    }
}

/// Which alerts give a notification and which a sound.
public struct AlertSettings: Equatable, Sendable {
    /// The alerts that show a notification.
    public var notifications: Set<AlertKind>
    /// The alerts that play a sound.
    public var sounds: Set<AlertKind>

    /// The settings before the user changes any: the block's, the break's and
    /// the focus interval's end, a planned block that is due and both session
    /// alerts give both, the warning gives neither.
    public static let standard = AlertSettings(
        notifications: [.blockEnd, .breakEnd, .focusEnd, .plannedBlockDue, .sessionWaiting, .sessionFinished],
        sounds: [.blockEnd, .breakEnd, .focusEnd, .plannedBlockDue, .sessionWaiting, .sessionFinished],
    )

    /// Settings with `notifications` and `sounds` switched on.
    public init(notifications: Set<AlertKind>, sounds: Set<AlertKind>) {
        self.notifications = notifications
        self.sounds = sounds
    }

    /// The one sound that plays when the moments of `kinds` passed between
    /// the same two settles: the first whose sound is on, so the timer's own
    /// alert, as ``AlertKind/due(from:rhythm:at:to:at:)`` picks it, before a
    /// planned block's. `nil` entries are skipped.
    public func sound(among kinds: [AlertKind?]) -> AlertKind? {
        kinds.compactMap(\.self).first { sounds.contains($0) }
    }
}

/// A notification that should be waiting to be shown at its moment.
public struct PlannedAlert: Equatable, Sendable {
    /// What it announces.
    public let kind: AlertKind
    /// When it is shown.
    public let date: Date
    /// The running block's workspace name, which the text names, or `nil`
    /// for the end of a break with no block.
    public let workspace: String?
    /// The minutes of the break that becomes due, for ``AlertKind/focusEnd``, otherwise `nil`.
    public let breakMinutes: Int?
    /// Whether the block waits for Resume after the break that ends, for ``AlertKind/breakEnd``.
    public let waitsForResume: Bool

    /// An alert of `kind` shown at `date`, naming `workspace`.
    public init(
        kind: AlertKind, date: Date, workspace: String?, breakMinutes: Int? = nil, waitsForResume: Bool = false,
    ) {
        self.kind = kind
        self.date = date
        self.workspace = workspace
        self.breakMinutes = breakMinutes
        self.waitsForResume = waitsForResume
    }

    /// The notifications that should be waiting for `status` at `now`, in the order of ``AlertKind``.
    ///
    /// While working or on a break: the block's end at its planned end, the
    /// warning ``AlertKind/warningLead`` before it while that lies ahead, on a
    /// break the break's end, unless the break is clipped at the block's end,
    /// which the block's end then announces alone, and with a `rhythm` the end
    /// of the focus interval after which the next planned break is due, but
    /// while a break is due none until it is taken or skipped. On a break that
    /// leaves the block paused: the break's end alone, since the rest moves
    /// later. On a break with no block: the break's end alone, with no
    /// workspace. Paused or idle: none, since nothing runs out. Only the kinds
    /// switched on in `settings` are planned. One kind is planned at most once,
    /// so its notification can be replaced.
    public static func plan(
        for status: TimerStatus,
        rhythm: FocusRhythm? = nil,
        workspace: String,
        settings: AlertSettings,
        at now: Date,
    ) -> [Self] {
        if status.state == .idleBreak {
            guard settings.notifications.contains(.breakEnd), let left = status.breakTimeLeft, left > 0 else {
                return []
            }
            return [Self(kind: .breakEnd, date: now.addingTimeInterval(left), workspace: nil)]
        }
        guard status.state == .working || status.state == .onBreak, let end = status.plannedEnd else { return [] }
        let waits = status.state == .onBreak && rhythm?.pausesAfterBreak == true
        var dates: [AlertKind: Date] = [:]
        if status.state == .onBreak, let left = status.breakTimeLeft, now.addingTimeInterval(left) < end {
            dates[.breakEnd] = now.addingTimeInterval(left)
        }
        // Adding the next focus end takes the one just shown off the screen, so it waits while a break is due.
        let nextBreak = rhythm?.isBreakDue == false ? rhythm?.nextBreak : nil
        if !waits {
            dates[.blockEnd] = end
            dates[.warning] = end.addingTimeInterval(-AlertKind.warningLead)
            dates[.focusEnd] = nextBreak?.start
        }
        return AlertKind.allCases.compactMap { kind in
            guard settings.notifications.contains(kind), let date = dates[kind], date > now else { return nil }
            return Self(
                kind: kind,
                date: date,
                workspace: workspace,
                breakMinutes: kind == .focusEnd ? nextBreak.map(\.minutes) : nil,
                waitsForResume: kind == .breakEnd && waits,
            )
        }
    }

    /// Whether `plan`, made for `now`, needs other notifications than
    /// `previous`, the plan asked for before it.
    ///
    /// One of `previous` whose moment came less than a second before `now` is
    /// left out: the plan for `now` no longer holds it, but its notification
    /// may still be on its way to the screen. So when nothing else changed,
    /// its removal waits for a later change. Two alerts give the same
    /// notification when they have the same kind, the same text, which the
    /// workspace, the break's minutes and the wait for Resume make, and the
    /// same rounded second, which is all a notification keeps.
    public static func isChange(from previous: [Self], to plan: [Self], at now: Date) -> Bool {
        isRequestChange(from: previous, to: plan, at: now, date: \.date) { $0.showsSame(as: $1) }
    }

    /// What replacing the requests of `pending` with those of `plan` at `now`
    /// leaves pending, and the kinds whose requests the removal must spare.
    ///
    /// A notification shows as its whole second begins, and the app counts it
    /// as on its way from then until a second after its moment. Removing its
    /// request then could take it away before it shows, so its kind is spared,
    /// and it stays in the pending plan while it is on its way, unless `plan`
    /// holds its kind, whose new request replaces it. Once shown, it is no
    /// longer pending, so sparing it costs nothing.
    ///
    /// A kind that `plan` holds at the same whole second as `pending` is
    /// spared too, whatever its text. Its add, which waits for the
    /// notification center, either replaces the request in time, or comes
    /// once that second has begun and is skipped, and the old request then
    /// shows it, with its old text rather than none.
    public static func replacing(
        _ pending: [Self], with plan: [Self], at now: Date,
    ) -> (pending: [Self], spared: Set<AlertKind>) {
        replacingRequests(pending, with: plan, at: now, date: \.date, request: \.kind)
    }

    private func showsSame(as other: Self) -> Bool {
        // Rounded, not cut to the second, as the plans were always compared.
        kind == other.kind && workspace == other.workspace && breakMinutes == other.breakMinutes
            && waitsForResume == other.waitsForResume
            && date.timeIntervalSinceReferenceDate.rounded() == other.date.timeIntervalSinceReferenceDate.rounded()
    }
}

/// Whether `plan`, made for `now`, needs other notifications than `previous`,
/// as ``PlannedAlert/isChange(from:to:at:)`` says, each alert's moment read
/// at `date`, and two alerts compared by `showsSame`.
func isRequestChange<Alert>(
    from previous: [Alert], to plan: [Alert], at now: Date, date: KeyPath<Alert, Date>,
    showsSame: (Alert, Alert) -> Bool,
) -> Bool {
    let left = previous.filter { !(0 ..< 1).contains(now.timeIntervalSince($0[keyPath: date])) }
    return !left.elementsEqual(plan, by: showsSame)
}

/// What replacing the requests of `pending` with those of `plan` at `now`
/// leaves pending, and the requests the removal must spare, as
/// ``PlannedAlert/replacing(_:with:at:)`` says, each alert's moment read at
/// `date`, and the request it replaces at `request`.
func replacingRequests<Alert, Request: Hashable>(
    _ pending: [Alert], with plan: [Alert], at now: Date, date: KeyPath<Alert, Date>,
    request: KeyPath<Alert, Request>,
) -> (pending: [Alert], spared: Set<Request>) {
    /// The second its notification shows in, as the trigger keeps it, in seconds since the reference date.
    func wholeSecond(_ alert: Alert) -> TimeInterval {
        alert[keyPath: date].timeIntervalSinceReferenceDate.rounded(.down)
    }
    let onTheirWay = pending.filter { alert in
        wholeSecond(alert) <= now.timeIntervalSinceReferenceDate && now.timeIntervalSince(alert[keyPath: date]) < 1
    }
    let unmoved = pending.filter { alert in
        plan.contains { $0[keyPath: request] == alert[keyPath: request] && wholeSecond($0) == wholeSecond(alert) }
    }
    let kept = onTheirWay.filter { alert in !plan.contains { $0[keyPath: request] == alert[keyPath: request] } }
    return (kept + plan, Set((onTheirWay + unmoved).map { $0[keyPath: request] }))
}
