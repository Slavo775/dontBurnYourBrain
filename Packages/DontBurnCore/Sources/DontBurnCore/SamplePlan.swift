#if DEBUG
import Foundation
import SwiftData

/// The day plan the Dev build gives the sample data with
/// `-DontBurnSamplePlan`, so a planned block can be seen becoming due within
/// a minute of launch, during a meeting too, a planned break due at launch,
/// a block in the evening, outside the working hours, a block a meeting
/// makes room in and gives back, that line beside a block the plan started,
/// and the panel without a plan, or History can compare past plans with
/// what happened.
/// `-DontBurnFixedTime` stops the clock, so nothing else ever becomes due.
/// Without the argument the sample plan is as it was.
///
/// The raw values are the values the argument takes.
public enum SamplePlan: String, Sendable {
    /// No planned item at all: no planned block and no planned break.
    case empty = "none"
    /// One more planned block, Acme on Web shop and `ACM-412`, following the
    /// first preset, for 30 minutes from a minute after launch.
    case soon
    /// The same block, from 10 minutes before launch, so it is due at once.
    case due
    /// The same block, from 30 seconds after launch, inside the meeting
    /// "Acme standup" of the Acme team calendar, from launch to 90 seconds
    /// after it, so it is announced when the meeting ends.
    case meeting
    /// Today's plan as it was, and two past days for History, see
    /// ``seedHistory(into:now:calendar:)``.
    case history
    /// The sample's lunch break, an hour, moved to 10 minutes before launch,
    /// so it is due at once.
    case lunch
    /// Today's plan as it was, and an Acme block on Web shop from 19:00 for
    /// an hour, with a note, see ``seedEvening(into:now:calendar:)``.
    case evening
    /// Today's plan as it was, and a two-hour Acme block clear of it and of
    /// the sample meetings, which a meeting makes room in once it is added,
    /// see ``seedRoom(into:now:calendar:)``.
    case room
    /// Today's plan as it was, the block of ``soon``, and a two-hour Acme
    /// block clear of both, which a meeting has made room in since launch,
    /// so the plan can start the first while the line of the second shows,
    /// see ``seedRoom(into:now:calendar:)``.
    case roomStart = "room-start"

    /// The case `raw` names, or `nil` for any other value, or one longer
    /// than 16 characters, which is not read at all.
    public init?(launchArgument raw: String?) {
        guard let raw, raw.utf8.count <= 16 else { return nil }
        self.init(rawValue: raw)
    }

    /// Changes the sample set in `context`, seeded at `now`, and saves it:
    /// removes every planned block and break for ``empty``, puts the only
    /// planned break 10 minutes before `now` for ``lunch``, changes nothing
    /// for ``history``, ``evening``, ``room`` and ``roomStart``, otherwise adds the block. The item is
    /// added as it is, so it may overlap the running block of a
    /// ``TimerScenario`` or a meeting, as an item planned before them does.
    public func apply(to context: ModelContext, now: Date) throws {
        let planned = TimeBlockState.planned.rawValue
        let work = TimeEntryKind.work.rawValue
        let pause = TimeEntryKind.break.rawValue
        switch self {
        case .history, .evening, .room, .roomStart:
            return
        case .empty, .lunch:
            if self == .empty {
                let blocks = FetchDescriptor<TimeBlock>(predicate: #Predicate {
                    $0.kindRaw == work && $0.stateRaw == planned
                })
                for block in try context.fetch(blocks) {
                    context.delete(block)
                }
            }
            let breaks = FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.kindRaw == pause })
            for plannedBreak in try context.fetch(breaks) {
                context.delete(plannedBreak)
            }
            if self == .lunch {
                context.insert(TimeBlock(
                    .break, plannedStart: Self.wholeSecond(now.addingTimeInterval(-10 * 60)), plannedMinutes: 60,
                    note: "Lunch",
                ))
            }
            return try context.save()
        case .soon, .due, .meeting:
            break
        }
        guard let acme = try WorkspaceRoster(context: context).activeWorkspaces().first(where: { $0.name == "Acme" })
        else { return }
        try addBlock(of: acme, at: start(at: now), to: context)
        try context.save()
    }

    /// Adds the block of ``soon`` in `acme` from `start` to `context`, unsaved.
    private func addBlock(of acme: Workspace, at start: Date, to context: ModelContext) throws {
        let block = TimeBlock(workspace: acme, plannedStart: start, plannedMinutes: 30)
        context.insert(block)
        try block.assign(acme.projects?.first { $0.name == "Web shop" })
        try block.link(fitting: SampleData.issues[0])
        if let preset = try PresetRoster(context: context).presets().first {
            block.follow(preset)
        }
    }

    /// The meetings it adds to the sample calendars at `now`: "Acme standup"
    /// for ``meeting``, otherwise none.
    public func meetings(at now: Date) -> [CalendarEvent] {
        guard self == .meeting else { return [] }
        return [CalendarEvent(
            id: "sample-acme-standup-\(Int(now.timeIntervalSince1970))", calendarID: SampleData.calendars[0].id,
            title: "Acme standup", start: Self.wholeSecond(now), end: Self.wholeSecond(now.addingTimeInterval(90)),
        )]
    }

    /// Where the block starts, at a whole second, as a notification keeps it.
    private func start(at now: Date) -> Date {
        switch self {
        case .empty, .soon, .history, .lunch, .evening, .room, .roomStart: Self.wholeSecond(now.addingTimeInterval(60))
        case .due: Self.wholeSecond(now.addingTimeInterval(-10 * 60))
        case .meeting: Self.wholeSecond(now.addingTimeInterval(30))
        }
    }

    /// `date` moved on to the next whole second.
    private static func wholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.up))
    }
}

public extension SamplePlan {
    /// For ``evening``, gives the sample set in `context`, seeded at `now`,
    /// an Acme block on Web shop from 19:00 for an hour on the day of `now`
    /// in `calendar`, outside the working hours of 9:00 to 17:00, with the
    /// note "Review the checkout PR", and saves
    /// it. Every other case changes nothing. It is added as it is, as
    /// ``apply(to:now:)`` adds its block, so after 19:00 it is missed.
    func seedEvening(into context: ModelContext, now: Date, calendar: Calendar) throws {
        guard self == .evening, let start = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now),
              let acme = try WorkspaceRoster(context: context).activeWorkspaces().first(where: { $0.name == "Acme" })
        else { return }
        let block = TimeBlock(workspace: acme, plannedStart: start, plannedMinutes: 60)
        block.note = "Review the checkout PR"
        context.insert(block)
        try block.assign(acme.projects?.first { $0.name == "Web shop" })
        try context.save()
    }

    /// For ``room``, gives the sample set in `context`, seeded at `now`, an
    /// Acme block on Web shop for two hours at the first quarter hour from
    /// 15 minutes after `now`, so it is not due yet, that keeps clear of
    /// every block and break of that day in `context` and of every timed
    /// sample meeting, counted or not, in `calendar`, and saves it. It
    /// returns the meeting "Acme sync" in the Acme team calendar from 30
    /// minutes into the block for 30 minutes, accepted, with others invited,
    /// so it counts, for the app to add later. Every other case changes
    /// nothing and returns `nil`, as ``room`` does when no such time is left that day.
    ///
    /// For ``roomStart``, first the block of ``soon``, from a minute after
    /// `now`, then the two-hour block, clear of it too, and the meeting, for
    /// the app to serve from launch. Its half hour has to be clear of the
    /// rest as well, so nothing holds or cuts it. When either time is not
    /// there, it adds nothing and throws ``SamplePlanError/noRoomToday``.
    @discardableResult
    func seedRoom(into context: ModelContext, now: Date, calendar: Calendar) throws -> CalendarEvent? {
        guard self == .room || self == .roomStart,
              let acme = try WorkspaceRoster(context: context).activeWorkspaces().first(where: { $0.name == "Acme" })
        else { return nil }
        let day = MeetingDay.bounds(ofDayContaining: now, in: calendar)
        let (from, until) = (day.start, day.end)
        let blocks = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate {
            $0.plannedStart >= from && $0.plannedStart < until
        }))
        var busy = blocks.map(\.plannedInterval) + SampleData.meetings(on: now, in: calendar)
            .filter { !$0.isAllDay }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        let starting = self == .roomStart ? DateInterval(start: start(at: now), duration: 30 * 60) : nil
        if let starting {
            guard !busy.contains(where: { $0.start < starting.end && $0.end > starting.start })
            else { throw SamplePlanError.noRoomToday }
            busy.append(starting)
        }
        // Every time zone in use lies a whole number of quarter hours off UTC.
        func quarter(_ date: Date) -> Date {
            Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 900).rounded(.up) * 900)
        }
        let length: TimeInterval = 2 * 60 * 60
        var start = quarter(now.addingTimeInterval(15 * 60))
        while start + length <= day.end {
            let end = start + length
            if let taken = busy.first(where: { $0.start < end && $0.end > start }) {
                start = quarter(taken.end)
                continue
            }
            if let starting {
                try addBlock(of: acme, at: starting.start, to: context)
            }
            let block = TimeBlock(workspace: acme, plannedStart: start, plannedMinutes: 120)
            context.insert(block)
            try block.assign(acme.projects?.first { $0.name == "Web shop" })
            try context.save()
            return CalendarEvent(
                id: "sample-acme-sync-\(Int(start.timeIntervalSince1970))", calendarID: SampleData.calendars[0].id,
                title: "Acme sync", start: start.addingTimeInterval(30 * 60), end: start.addingTimeInterval(60 * 60),
            )
        }
        if starting != nil {
            throw SamplePlanError.noRoomToday
        }
        return nil
    }

    /// For ``history``, gives the sample set in `context`, seeded at `now`,
    /// two past days for History, with hours read in `calendar`, and saves
    /// it. Every other case changes nothing. Call it after
    /// ``SampleData/seedHistory(into:now:calendar:)``, whose entries on
    /// those two days it replaces.
    ///
    /// Seven days before the day of `now`, a planned day: Acme work from
    /// 9:00 to 9:30 with no block; Acme on Web shop and `ACM-412`, planned
    /// from 11:30 for 1:30 and started late, at 11:45, so it ran to 13:15;
    /// Globex on Data platform, planned from 13:30 for 1:30, started on time
    /// and made 30 minutes longer, so it ran to 15:30; Personal on Side
    /// project, planned from 16:00 for 0:45 and missed; and Globex on Data
    /// platform started by hand at 16:00 for 30 minutes. History compares
    /// Acme 1:30 planned against 2:00 done, Globex 1:30 against 2:30,
    /// Personal 0:45 against 0:00, and 1:00 unplanned. Eight days before, a
    /// day off for every workspace by hand, with nothing tracked and an Acme
    /// block from 14:00 for an hour still planned, so it is missed, and the
    /// day is left out of the comparison.
    func seedHistory(into context: ModelContext, now: Date, calendar: Calendar) throws {
        guard self == .history else { return }
        let workspaces = try Dictionary(
            context.fetch(FetchDescriptor<Workspace>()).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first },
        )
        let projects = try Dictionary(
            context.fetch(FetchDescriptor<Project>()).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first },
        )
        let today = calendar.startOfDay(for: now)
        guard let acme = workspaces["Acme"], let globex = workspaces["Globex"], let personal = workspaces["Personal"],
              let webShop = projects["Web shop"], let dataPlatform = projects["Data platform"],
              let planned = calendar.date(byAdding: .day, value: -7, to: today),
              let off = calendar.date(byAdding: .day, value: -8, to: today)
        else { return }
        for day in [planned, off] {
            let next = MeetingDay.bounds(ofDayContaining: day, in: calendar).end
            for entry in try context.fetch(FetchDescriptor<TimeEntry>(
                predicate: #Predicate { $0.start >= day && $0.start < next },
            )) {
                context.delete(entry)
            }
        }
        // The moment `hour`:`minute` on `day`.
        func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func block(_ workspace: Workspace, _ project: Project?, plan: (Date, Int)?, start: Date, ran: Int) throws {
            let (block, entry) = try Self.block(workspace, project, plan: plan, start: start, ran: ran)
            context.insert(block)
            context.insert(entry)
        }
        let early = TimeEntry(workspace: acme, start: at(planned, 9, 0), end: at(planned, 9, 30))
        context.insert(early)
        try early.assign(projects["Mobile app"])
        try block(acme, webShop, plan: (at(planned, 11, 30), 90), start: at(planned, 11, 45), ran: 90)
        try block(globex, dataPlatform, plan: (at(planned, 13, 30), 90), start: at(planned, 13, 30), ran: 120)
        try block(globex, dataPlatform, plan: nil, start: at(planned, 16, 0), ran: 30)
        let missed = TimeBlock(workspace: personal, plannedStart: at(planned, 16, 0), plannedMinutes: 45)
        context.insert(missed)
        try missed.assign(projects["Side project"])
        let offDay = TimeBlock(workspace: acme, plannedStart: at(off, 14, 0), plannedMinutes: 60)
        context.insert(offDay)
        try offDay.assign(webShop)
        try TimeOffPlanner(context: context).takeDayOff(off, in: calendar, for: nil)
        try context.save()
    }

    /// A block of `workspace` on `project`, planned from `plan` for its
    /// minutes when it kept a plan, that ran from `start` for `ran` minutes,
    /// and one work entry over that time, not yet inserted. Web shop's name
    /// `ACM-412` from Acme's Jira.
    private static func block(
        _ workspace: Workspace, _ project: Project?, plan: (start: Date, minutes: Int)?, start: Date, ran: Int,
    ) throws -> (TimeBlock, TimeEntry) {
        let block = TimeBlock(workspace: workspace, plannedStart: start, plannedMinutes: ran, state: .done)
        block.keptPlannedStart = plan?.start
        block.keptPlannedMinutes = plan?.minutes
        let end = start.addingTimeInterval(TimeInterval(ran * 60))
        let entry = TimeEntry(workspace: workspace, start: start, end: end, block: block)
        try block.assign(project)
        try entry.assign(project)
        if project?.name == "Web shop" {
            try block.link(SampleData.issues[0], from: project?.trackerAccount)
            try entry.link(SampleData.issues[0], from: project?.trackerAccount)
        }
        return (block, entry)
    }
}

/// Why a ``SamplePlan`` seeds nothing.
public enum SamplePlanError: LocalizedError {
    /// ``SamplePlan/roomStart`` found no time today for both of its blocks.
    case noRoomToday

    public var errorDescription: String? {
        "-DontBurnSamplePlan room-start found no time today: the half hour from a minute after launch has to be "
            + "clear of the sample plan and meetings, and two hours clear of them have to follow before midnight. "
            + "Nothing was added."
    }
}
#endif
