import DontBurnCore
import os
import SwiftData
import SwiftUI

/// One day's entries and totals, with Add, Edit, Split and Delete: today, a
/// later day, or an earlier one, chosen with the day buttons, see
/// ``PlanDayButtons`` and ``ShownDay``. Today and a later day are planned on
/// their timeline, see ``TodayPlan``. A switch in the header,
/// ``TimelineListSwitch``, goes to the list and back, which shows the same
/// day as rows, see ``DayListView``. Today and a later day open on the
/// timeline while a calendar counts or the day has a planned block,
/// otherwise on the list, as before the plan, see ``DayOpening``. Its
/// heading names the shown day, see ``DayHeading``. Today and an earlier
/// day with time for a tracker that keeps time have a line under it that
/// opens their Time review, and their entries "Log to KEY…", see
/// ``DayReview``.
///
/// An earlier day is over. It opens on its read-only timeline, see
/// ``HistoryPlanView``, when its plan compares, see ``PastPlan/compares``,
/// otherwise on its list, and nothing can be planned on it. It reads its
/// meetings and time off once, see ``TimeOffReader``, and is drawn once,
/// and again after each save.
///
/// A day whose plan or timeline cannot be read lists its entries alone, and
/// one whose entries cannot be read says so, see ``DayRead``.
struct DayView: View {
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void
    /// Opens Time review on a day, narrowed to a row, or whole with `nil`, or
    /// `nil` for no line under the heading and nothing to log, see ``DayReview``.
    var openReview: ((Date, TimeReview.RowID?) -> Void)?

    @State private var form: EntryForm.Mode?
    @State private var splitting: TimeEntry?
    @State private var deleting: TimeEntry?
    @State private var deleteError: EntryChangeError?
    /// Whether the timeline or the list shows, see ``DayOpening``.
    @State private var opening = DayOpening()
    /// The day shown: today, a later day or an earlier one.
    @State private var shown: ShownDay
    /// The meetings of the later day shown, see ``LaterMeetings``.
    @State private var laterMeetings: MeetingDay?
    /// Counts the changes of the plan, so Today draws a change at once.
    @State private var planChanges = 0
    /// Whether the day is too narrow for the header's words, see ``TimelineListSwitch``.
    @State private var isNarrow = false
    /// When the store last saved, so an earlier day, which does not tick, shows each change.
    @State private var savedAt = Date.distantPast
    /// The day the page last ticked into, so the toolbar, which does not tick, names the days around the new today.
    @State private var drawnToday = Date.distantPast

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(Countdown.self) private var countdown: Countdown?
    @Environment(\.trackers) private var trackers
    @Environment(\.isWindowVisible) private var isWindowVisible

    /// Today, or the day that holds `day`.
    init(
        context: ModelContext, fixedTime: Date?, day: Date? = nil, onChange: @escaping () -> Void,
        openReview: ((Date, TimeReview.RowID?) -> Void)? = nil,
    ) {
        self.context = context
        self.fixedTime = fixedTime
        self.onChange = onChange
        self.openReview = openReview
        _shown = State(initialValue: day.map { ShownDay(showing: $0, at: fixedTime ?? .now, in: .current) } ?? .init())
    }

    private var now: Date {
        fixedTime ?? .now
    }

    private var press: DayPress {
        DayPress(shown: $shown, opening: $opening, fixedTime: fixedTime)
    }

    var body: some View {
        let isPast = !shown.canPlan(at: now, in: .current)
        // An earlier day reads its meetings and time off once, as History did. Today's
        // follow the calendars, and a later day's are read by `LaterMeetings`.
        let pastBounds = isPast ? MeetingDay.bounds(ofDayContaining: shownDay(at: now), in: .current) : nil
        TimeOffReader(context: context, interval: pastBounds) { timeOff, meetings in
            // The shown day's alone: until its read ends, the reader still holds the day just left.
            let notes = timeOff.first { $0.day == pastBounds?.start }?.notes ?? []
            page(past: isPast ? pastDay(meetings: meetings) : nil, timeOff: notes)
        }
        .modifier(DayKeys(press: press))
        // A change of the plan moves its blocks at once, and smoothly.
        .animation(.snappy, value: planChanges)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { isNarrow = $0 }
        .modifier(LaterMeetings(day: shown.laterDay(at: now, in: .current), meetings: $laterMeetings))
        .modifier(MeetingDesk(context: context, fixedTime: fixedTime, onChange: onChange))
        .sheet(item: $form) { mode in
            EntryForm(mode: mode, context: context, fixedTime: fixedTime, onChange: onChange)
        }
        .sheet(item: $splitting) { entry in
            SplitForm(entry: entry, context: context, fixedTime: fixedTime, onChange: onChange)
        }
        .confirmationDialog(
            "Delete this entry?",
            isPresented: Binding(get: { deleting != nil }, set: {
                if !$0 {
                    deleting = nil
                }
            }),
            presenting: deleting,
        ) { entry in
            Button("Delete", role: .destructive) {
                delete(entry)
            }
            // Return confirms, with Keyboard navigation off too, and Escape cancels. A destructive button
            // takes the default only beside a Cancel of our own: with macOS's, the dialog has none.
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            let name = entry.workspace?.name.shownName ?? ""
            Text("\(name) \(timeRange(entry.start, entry.end ?? now)) is removed for good.")
        }
        .alert(
            "The entry was not deleted",
            isPresented: Binding(get: { deleteError != nil }, set: {
                if !$0 {
                    deleteError = nil
                }
            }),
            presenting: deleteError,
        ) { _ in
            Button("OK") {}
        } message: { error in
            Text(error.sentence)
        }
    }

    /// The shown day with its heading and toolbar, with `past` for an
    /// earlier day, which has `timeOff`.
    private func page(past: PastDay?, timeOff: [DayTimeOff.Note]) -> some View {
        // Every second while the window shows, so the running entry and the totals count up.
        let ticks = past == nil && isWindowVisible
        return TimelineView(SteppedSchedule { ticks ? $0.addingTimeInterval(1) : nil }) { timeline in
            // An earlier day is over, so it is drawn once, and again after each save, and reads the clock
            // when it draws. Read before `fixedTime`, so a save draws it again at a fixed time too.
            let saved = savedAt
            let now = fixedTime ?? (past == nil ? timeline.date : max(.now, saved))
            let day = shownDay(at: now)
            let review = dayReview(of: day, at: now)
            content(day: day, now: now, past: past)
                .environment(\.dayReview, review)
                // The whole height, so the heading stays at the top over an empty day's line too.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: Calendar.current.startOfDay(for: now)) { drawnToday = $1 }
                .navigationTitle(dayTitle(of: day, now: now))
                // Today names its day once, large, in its heading, and the toolbar keeps its room for the buttons.
                .toolbar(removing: .title)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        DayHeading(day: day, now: now)
                        if let review, let line = review.review.dayLine {
                            DayReviewLine(line: line) { review.open(nil) }
                                // SwiftUI's ⇧⌘L keeps the action its button had when it first showed, while
                                // a click takes the latest. So each day gets a line of its own, or the key
                                // would open the review of the first day shown.
                                .id(Calendar.current.startOfDay(for: day))
                        }
                        if past != nil {
                            DayTimeOffBands(notes: timeOff)
                        } else {
                            // Past the timeline's 20 pt and its 46 pt gutter of hours, as its items.
                            TimeOffBands(
                                context: context, now: now, workspaces: workspaces,
                                leading: showsTimeline(
                                    at: now, hasPlan: hasPlan(on: day, at: now, past: nil),
                                ) ? 66 : 20,
                                laterDay: shown.laterDay(at: now, in: .current).map(meetings(on:)),
                            )
                        }
                    }
                }
        }
        .toolbar { toolbar(past: past) }
    }

    /// The day buttons, the Timeline/List switch and Add entry, with `past` for an earlier day.
    @ToolbarContentBuilder
    private func toolbar(past: PastDay?) -> some ToolbarContent {
        // With no title in the toolbar, the buttons keep their place at its trailing edge.
        ToolbarSpacer(.flexible)
        PlanDayButtons(shown: shown, press: press, now: max(now, drawnToday), isNarrow: isNarrow)
        TimelineListSwitch(
            showsList: Binding(
                get: { !showsTimeline(at: now, hasPlan: hasPlan(on: shownDay(at: now), at: now, past: past)) },
                set: { opening.choose(showsList: $0) },
            ),
            isNarrow: isNarrow,
        )
        ToolbarItem {
            Button("Add entry", systemImage: "plus") {
                // On an earlier day, that day. Otherwise today, since an entry never lies ahead.
                form = .add(day: min(shownDay(at: now), now))
            }
        }
    }

    /// The day `day` at `now`: today or a later day with its plan on its
    /// timeline, an earlier day, `past`, on its read-only timeline, or its list.
    @ViewBuilder
    private func content(day: Date, now: Date, past: PastDay?) -> some View {
        if let past {
            content(past.read({ log(of: day, at: now) }, at: now), of: day, at: now) { log, timeline, plan in
                if showsTimeline(at: now, hasPlan: plan.compares) {
                    HistoryPlanView(timeline: timeline, past: plan, now: now)
                } else {
                    list(DayList(timeline, past: plan), log: log, planning: nil, at: now)
                }
            }
        } else {
            content(plannedRead(of: day, at: now), of: day, at: now) { log, timeline, planning in
                if showsTimeline(at: now, hasPlan: !planning.plan.isEmpty) {
                    TodayPlan(
                        timeline: timeline, planning: planning, now: now, context: context, fixedTime: fixedTime,
                    ) {
                        opening.notePlanChange(onList: false)
                        planChanges += 1
                        onChange()
                    }
                } else {
                    list(DayList(timeline, planning: planning), log: log, planning: planning, at: now)
                }
            }
        }
    }

    /// The day `day` as `read` at `now`: drawn `whole`, or its entries alone
    /// under the line that says what could not be read, in both positions of
    /// the switch, or a note when its entries could not be read. The log has
    /// the reason.
    @ViewBuilder
    private func content<Plan>(
        _ read: DayRead<Plan>, of day: Date, at now: Date,
        @ViewBuilder whole: (DayLog, DayTimeline, Plan) -> some View,
    ) -> some View {
        switch read {
        case let .whole(log, timeline, plan):
            whole(log, timeline, plan)
                .navigationSubtitle(daySubtitle(of: day, now: now))
        case let .entriesOnly(log, entries):
            list(entries, log: log, planning: nil, at: now)
                .navigationSubtitle(daySubtitle(of: day, now: now))
        case .unreadable:
            unreadable
        }
    }

    /// The day's `list` at `now`, with the totals of `log` and `planning`,
    /// the plan of today or a later day, or `nil` for an earlier day.
    private func list(_ list: DayList, log: DayLog, planning: PlanningDay?, at now: Date) -> DayListView {
        DayListView(
            list: list, log: log, planning: planning, now: now, context: context, fixedTime: fixedTime,
            entries: EntryActions(
                edit: { form = .edit($0) }, split: { splitting = $0 }, delete: { deleting = $0 },
            ),
        ) {
            opening.notePlanChange(onList: true)
            planChanges += 1
            onChange()
        }
    }

    private var unreadable: some View {
        ContentUnavailableView("The entries could not be read", systemImage: "exclamationmark.triangle")
    }

    /// Today or a later day `day` at `now`, as far as it can be read, see
    /// ``DayRead``. Each part that cannot be read is logged with its reason.
    private func plannedRead(of day: Date, at now: Date) -> DayRead<PlanningDay> {
        let meetings = meetings(on: day)
        let hours = countdown?.workingHours.hours ?? .standard
        return DayRead(calendar: .current) {
            log(of: day, at: now)
        } plan: { _ in
            do {
                return try PlanningDay(meetings, workingHours: hours, in: context, now: now)
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                    .error("Could not read the day's plan: \(error.localizedDescription)")
                return nil
            }
        } timeline: { log in
            do {
                return try DayTimeline(
                    day: log.day, entries: log.items, meetings: meetings,
                    choices: calendars?.choices ?? CalendarChoices([]), in: context, now: now, calendar: .current,
                    workingHours: hours,
                )
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                    .error("Could not read the day's timeline: \(error.localizedDescription)")
                return nil
            }
        }
    }

    private func delete(_ entry: TimeEntry) {
        do {
            try EntryEditor(context: context).delete(entry, at: fixedTime ?? .now)
        } catch let error as EntryChangeError {
            deleteError = error
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not delete an entry: \(error.localizedDescription)")
        }
        onChange()
    }
}

private extension DayView {
    /// The meetings of the day that holds `day`, see ``MeetingDay/shown(on:today:later:in:)``.
    func meetings(on day: Date) -> MeetingDay {
        .shown(on: day, today: calendars?.today, later: laterMeetings, in: .current)
    }

    /// The log of `day` at `now`, or `nil` once the reason it could not be read is logged.
    func log(of day: Date, at now: Date) -> DayLog? {
        do {
            return try DayLog(day: day, in: context, now: now, calendar: .current)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read a day's entries: \(error.localizedDescription)")
            return nil
        }
    }

    /// The review of `day` at `now`, which logs from the day view, or `nil`
    /// with no trackers, for a later day, which has nothing to log, or once
    /// the reason it could not be read is logged. With no tracker that keeps
    /// time it has no rows, so nothing of it shows.
    func dayReview(of day: Date, at now: Date) -> DayReview? {
        guard let openReview, let trackers, day <= now else { return nil }
        do {
            // ponytail: one review per draw, and today draws every second, each reading the day's entries,
            // changes and pushes again. Hand it the day's log if that ever shows in a profile.
            let review = try trackers.review(of: day, in: context, at: now)
            return DayReview(review: review) { openReview(day, $0) }
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not read a day's review: \(error.localizedDescription)")
            return nil
        }
    }

    /// The active workspaces, in their order, or none once the reason they
    /// could not be read is logged.
    var workspaces: [Workspace] {
        do {
            return try WorkspaceRoster(context: context).activeWorkspaces()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read the workspaces: \(error.localizedDescription)")
            return []
        }
    }

    /// An earlier day, with the days read for it in `meetings`, whose plan
    /// it compares with what happened.
    func pastDay(meetings: [MeetingDay]) -> PastDay {
        PastDay(context: context, meetings: meetings, workingHours: countdown?.workingHours.hours ?? .standard)
    }

    /// The day shown at `now`: today, a later day or an earlier one.
    func shownDay(at now: Date) -> Date {
        shown.day(at: now, in: .current)
    }

    /// Whether the day that holds `day` has a plan at `now`, as
    /// ``DayOpening`` reads it: an earlier day, `past`, one that compares,
    /// another day a planned block or break. A plan that cannot be read has
    /// none, and ``plannedRead(of:at:)`` or ``PastDay`` logs why.
    func hasPlan(on day: Date, at now: Date, past: PastDay?) -> Bool {
        guard let past else { return (try? DayPlan(meetings(on: day), in: context, now: now))?.isEmpty == false }
        return log(of: day, at: now).map { past.compares($0, at: now) } ?? false
    }

    /// Whether the timeline shows for the day shown at `now`, which `hasPlan`, see ``DayOpening``.
    func showsTimeline(at now: Date, hasPlan: @autoclosure () -> Bool) -> Bool {
        opening.showsTimeline(
            on: shown.kind(at: now, in: .current), calendarCounts: calendars?.today != nil, hasPlan: hasPlan(),
        )
    }
}

#Preview {
    if let container = ModelContainer.sample {
        DayView(context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), onChange: {})
            .frame(width: 700, height: 400)
    }
}
