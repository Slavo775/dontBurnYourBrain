import AppKit
import DontBurnCore
import EventKit
import os
import SwiftData

extension CalendarConnection {
    /// The Mac's calendars of this launch, with the choices and the "Not
    /// going" marks kept in `local`, the meetings `synced` tracks never
    /// skipped, and the meetings of the day that holds now, or the frozen
    /// ``DontBurnApp/fixedTime``, in the Mac's time zone of the moment,
    /// followed while the app runs, or `nil` without a local store. Reading
    /// asks nothing, so nothing here causes the permission's prompt.
    ///
    /// With the sample data the app never reaches EventKit, not even for the
    /// permission: the sample calendars of ``SampleData/calendarReader(in:)``,
    /// with a stand-in permission that `-DontBurnCalendarAccess notAsked`,
    /// `allowed` or `refused` sets, allowed by default. So a Dev build the
    /// owner once allowed never lists his calendars in a check. Without the
    /// sample data the argument is ignored, and a Release build reads no
    /// launch argument at all.
    ///
    /// With the sample data, `-DontBurnSampleTimeOff globex`, `every` or
    /// `half-day` adds the Out of office of that ``SampleTimeOff`` on the
    /// sample's day and the day before, Globex's of that day worked anyway,
    /// and for `every` the day off by hand in `synced`. `-DontBurnSamplePlan
    /// soon`, `due`, `meeting`, `none`, `history`, `lunch`, `evening`,
    /// `room` or `room-start` changes the sample plan in `synced` as that
    /// ``SamplePlan`` says, and serves its meeting. For `room` the meeting
    /// comes 20 seconds after the launch and goes 2 minutes after it, see
    /// ``stage(_:on:)``, and for `room-start` it is there from the launch.
    static func followed(sampleData: Bool, local: ModelContainer?, synced: ModelContainer?) -> CalendarConnection? {
        guard let local else { return nil }
        let now = { DontBurnApp.fixedTime ?? .now }
        let calendars: CalendarConnection
        if sampleData {
            let access = CalendarAccess(launchArgument: DontBurnApp.launchArgument("DontBurnCalendarAccess"))
            let timeOff = SampleTimeOff(launchArgument: DontBurnApp.launchArgument("DontBurnSampleTimeOff"))
            if let timeOff, let context = synced?.mainContext {
                do {
                    try SampleData.seedTimeOff(timeOff, into: context, now: now(), calendar: .autoupdatingCurrent)
                } catch {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                        .error("The sample day off could not be taken: \(error.localizedDescription)")
                }
            }
            let plan = SamplePlan(launchArgument: DontBurnApp.launchArgument("DontBurnSamplePlan"))
            var meeting: CalendarEvent?
            if let plan, let context = synced?.mainContext {
                do {
                    try plan.apply(to: context, now: now())
                    try plan.seedHistory(into: context, now: now(), calendar: .autoupdatingCurrent)
                    try plan.seedEvening(into: context, now: now(), calendar: .autoupdatingCurrent)
                    meeting = try plan.seedRoom(into: context, now: now(), calendar: .autoupdatingCurrent)
                } catch {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
                        .error("The sample plan could not be changed: \(error.localizedDescription)")
                }
            }
            let reader = SampleData.calendarReader(
                in: .autoupdatingCurrent,
                events: (timeOff.map { SampleData.outOfOffice($0, on: now(), in: .autoupdatingCurrent) } ?? [])
                    + (plan?.meetings(at: now()) ?? []) + (plan == .roomStart ? meeting.map { [$0] } ?? [] : []),
            )
            calendars = CalendarConnection(
                permission: StandInCalendarPermission(access ?? .allowed), reader: reader, context: local.mainContext,
                today: (.autoupdatingCurrent, now), synced: synced?.mainContext,
            )
            if plan == .room, let meeting {
                stage(meeting, on: reader)
            }
        } else {
            let eventKit = EventKitCalendar()
            calendars = CalendarConnection(
                permission: eventKit, reader: eventKit, context: local.mainContext,
                today: (.autoupdatingCurrent, now), synced: synced?.mainContext,
            )
        }
        calendars.followWhileRunning()
        return calendars
    }

    /// Adds `meeting` to the sample calendar of `reader` 20 seconds after
    /// the launch, and takes it away again 2 minutes after it, so a meeting
    /// that makes room and one that gives it back can be watched in one run,
    /// on a frozen clock too, which these timers do not read.
    private static func stage(_ meeting: CalendarEvent, on reader: SampleCalendar) {
        for (delay, adds) in [(20.0, true), (120.0, false)] {
            let timer = Timer(timeInterval: delay, repeats: false) { _ in
                if adds {
                    reader.save(meeting)
                } else {
                    reader.remove(meeting.id)
                }
            }
            // Common modes, so it fires while a menu is open too.
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    /// Follows the calendars for the app's whole run: every change of the
    /// calendar store, each new day, and each new time zone.
    private func followWhileRunning() {
        let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
        // The error's description alone, never a meeting's title.
        let failed = { (error: any Error) in
            log.error("The calendars could not be read: \(error.localizedDescription)")
        }
        // Bare tasks, because they last as long as the app, which no view does.
        Task {
            do {
                try await follow(onFailure: failed)
            } catch {
                log.error("The calendars stopped being followed: \(error.localizedDescription)")
            }
        }
        // Foundation posts the first at midnight, and on wake when the day
        // changed during sleep. The second moves the day's bounds.
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            Task {
                for await _ in NotificationCenter.default.notifications(named: name) {
                    do {
                        try await reload()
                    } catch {
                        failed(error)
                    }
                }
            }
        }
    }
}

/// The Mac's calendars, read through EventKit from the calendar store the Mac
/// already keeps, with every account added in System Settings.
///
/// It only reads, and never writes to a calendar. Until the user allows full
/// access to events it lists no calendar and no event. It asks for the
/// permission only in ``requestAccess()``, and makes its event store only
/// there or once access is allowed. Calendar, account and event names are
/// never logged.
actor EventKitCalendar: CalendarReading, CalendarPermission {
    /// One store for the launch, as Apple advises, made the first time the
    /// permission is asked or a calendar is read.
    private lazy var store = EKEventStore()

    /// The permission for events, read without asking. Allowed only with
    /// full access: "add events only" reads nothing, so it counts as refused.
    nonisolated func access() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notAsked
        case .fullAccess: .allowed
        case .denied, .restricted, .writeOnly: .refused
        @unknown default: .refused
        }
    }

    /// Asks macOS for full access to events, which shows its prompt with the
    /// reason from the Info.plist, the first time only.
    func requestAccess() async -> CalendarAccess {
        guard access() == .notAsked else { return access() }
        // The callback form, so the store never leaves this actor. Sendable,
        // so the callback is not taken as the actor's: EventKit calls it on
        // a queue of its own.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            store.requestFullAccessToEvents { @Sendable _, error in
                if let error {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                        .error("Asking for calendar access failed: \(error.localizedDescription)")
                }
                done.resume()
            }
        }
        return access()
    }

    /// Every calendar of events, with its account and color.
    func calendars() -> [EventCalendar] {
        guard access() == .allowed else { return [] }
        return store.calendars(for: .event).map { calendar in
            let color = (calendar.color as NSColor?)?.usingColorSpace(.sRGB).map {
                CalendarColor(red: $0.redComponent, green: $0.greenComponent, blue: $0.blueComponent)
            }
            return EventCalendar(
                id: calendar.calendarIdentifier, title: calendar.title,
                account: (calendar.source as EKSource?)?.title ?? "", color: color,
            )
        }
    }

    /// Every event of the calendars of `calendarIDs` that lies at least
    /// partly inside `interval`, whole.
    func events(touching interval: DateInterval, in calendarIDs: Set<String>) -> [CalendarEvent] {
        guard access() == .allowed else { return [] }
        let calendars = calendarIDs.compactMap { store.calendar(withIdentifier: $0) }
        // EventKit reads every calendar for none, so none found reads nothing.
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: calendars)
        return store.events(matching: predicate).compactMap(Self.event).filter {
            $0.start < interval.end && $0.end > interval.start
        }
    }

    /// Yields at each `EKEventStoreChanged`. A burst of them waits as one, so
    /// it is one reload.
    nonisolated func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        // Any store's change: the app keeps one store.
        // Unsafe: only `removeObserver` reads it, which may run on any thread.
        nonisolated(unsafe) let observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: nil, queue: nil,
        ) { _ in
            continuation.yield()
        }
        continuation.onTermination = { _ in
            NotificationCenter.default.removeObserver(observer)
        }
        return stream
    }

    /// Asks EventKit to fetch the accounts from their servers, which it does
    /// only when it finds it needed. What it fetches arrives through ``changes()``.
    func refetch() {
        guard access() == .allowed else { return }
        store.refreshSourcesIfNecessary()
    }

    /// `event` as a plain value, with only the fields the rules need, or
    /// `nil` without its times.
    private static func event(_ event: EKEvent) -> CalendarEvent? {
        guard let start = event.startDate as Date?, let end = event.endDate as Date? else { return nil }
        let attendees = event.attendees ?? []
        return CalendarEvent(
            id: event.eventIdentifier as String? ?? "",
            key: key(of: event),
            seriesKey: seriesKey(of: event),
            calendarID: (event.calendar as EKCalendar?)?.calendarIdentifier ?? "",
            title: event.title as String? ?? "",
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            answer: attendees.first(where: \.isCurrentUser).map { answer($0.participantStatus) } ?? .notAnInvitation,
            availability: availability(event.availability),
            hasOtherAttendees: attendees.contains { !$0.isCurrentUser },
        )
    }

    /// The identity of `event` that stays when it moves, for
    /// ``CalendarEvent/key``: the server's identifier, which other Macs share
    /// and which a move to another calendar or a sync keeps, unlike
    /// `eventIdentifier`. Every occurrence of a repeating event shares it, so
    /// one occurrence adds its original start, which stays when it alone is
    /// moved. Empty without an identifier, and such a meeting is never offered.
    private static func key(of event: EKEvent) -> String {
        let id = serverID(of: event)
        guard !id.isEmpty, event.hasRecurrenceRules || event.isDetached,
              let original = event.occurrenceDate as Date?
        else { return id }
        return "\(id) \(Int(original.timeIntervalSince1970))"
    }

    /// The identity every occurrence of a repeating `event` shares, for
    /// ``CalendarEvent/seriesKey``: the server's identifier, which ``key(of:)``
    /// starts with. `nil` for an event that does not repeat, or without an
    /// identifier. An organizer's change to "this and following" may split
    /// the series under a new identifier, which a mark of the old one misses.
    private static func seriesKey(of event: EKEvent) -> String? {
        let id = serverID(of: event)
        return !id.isEmpty && (event.hasRecurrenceRules || event.isDetached) ? id : nil
    }

    /// The server's identifier of `event`, or else this Mac's, or empty.
    private static func serverID(of event: EKEvent) -> String {
        event.calendarItemExternalIdentifier as String? ?? event.eventIdentifier as String? ?? ""
    }

    /// Whether the event's time shows as free, unavailable or busy. Tentative,
    /// and a calendar that keeps no availability, read as busy.
    private static func availability(_ availability: EKEventAvailability) -> EventAvailability {
        switch availability {
        case .free: .free
        case .unavailable: .unavailable
        case .busy, .tentative, .notSupported: .busy
        @unknown default: .busy
        }
    }

    /// The user's answer, from his own status among the attendees.
    private static func answer(_ status: EKParticipantStatus) -> InvitationAnswer {
        switch status {
        case .accepted, .completed, .inProcess: .accepted
        case .tentative: .tentative
        case .declined, .delegated: .declined
        case .pending, .unknown: .unanswered
        @unknown default: .unanswered
        }
    }
}
