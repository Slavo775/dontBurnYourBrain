import DontBurnCore
import os
import SwiftData
import SwiftUI

/// One day's entries and totals, with Add, Edit, Split and Delete: today, a
/// later day, or an earlier one, chosen with the day buttons, see
/// ``PlanDayButtons`` and ``ShownDay``. Today and a later day are planned on
/// their timeline, see ``TodayPlan``. A switch in the header,
/// ``TimelineListSwitch``, goes to the list and back. Today and a later day
/// open on the timeline while a calendar counts or the day has a planned
/// block, otherwise on the list, as before the plan. Its heading names the
/// shown day, see ``DayHeading``.
///
/// An earlier day is over. It opens on its read-only timeline, see
/// ``HistoryPlanView``, when its plan compares, see ``PastPlan/compares``,
/// otherwise on its list, and nothing can be planned on it. It reads its
/// meetings and time off once, see ``TimeOffReader``, and is drawn once,
/// and again after each save.
struct DayView: View {
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void

    @State private var form: EntryForm.Mode?
    @State private var splitting: TimeEntry?
    @State private var deleting: TimeEntry?
    @State private var deleteError: EntryChangeError?
    /// Whether the list shows, as the switch chose, or `nil` until then, see
    /// ``showsTimeline(opens:)``. A change of the plan chooses the timeline.
    @State private var picksList: Bool?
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

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(Countdown.self) private var countdown: Countdown?

    /// Today, or the day that holds `day`.
    init(context: ModelContext, fixedTime: Date?, day: Date? = nil, onChange: @escaping () -> Void) {
        self.context = context
        self.fixedTime = fixedTime
        self.onChange = onChange
        let shown = day.map { ShownDay(showing: $0, at: fixedTime ?? .now, in: .current) }
        _shown = State(initialValue: shown ?? ShownDay())
    }

    private var now: Date {
        fixedTime ?? .now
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
        // A change of the plan moves its blocks at once, and smoothly.
        .animation(.snappy, value: planChanges)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { isNarrow = $0 }
        .modifier(LaterMeetings(day: shown.laterDay(at: now, in: .current), meetings: $laterMeetings))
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
        // Every second, so the running entry and the totals count up. An
        // earlier day is over, so it is drawn once, and again after each save.
        let ticks = past == nil
        return TimelineView(SteppedSchedule { ticks ? $0.addingTimeInterval(1) : nil }) { timeline in
            // An earlier day reads the clock when it draws, after a save too. Read
            // before `fixedTime`, so a save draws it again at a fixed time too.
            let saved = savedAt
            let now = fixedTime ?? (ticks ? timeline.date : max(.now, saved))
            let day = shownDay(at: now)
            content(day: day, now: now, past: past)
                // The whole height, so the heading stays at the top over "Nothing tracked" too.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(dayTitle(of: day, now: now))
                // Today names its day once, large, in its heading, and the toolbar keeps its room for the buttons.
                .toolbar(removing: .title)
                // Keeps the smallest window at 601 pt with the 210 pt sidebar, as the toolbar's title did.
                .frame(minWidth: 391)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        DayHeading(day: day, now: now)
                        if past != nil {
                            DayTimeOffBands(notes: timeOff)
                        } else {
                            // Past the timeline's 20 pt and its 46 pt gutter of hours, as its items.
                            TimeOffBands(
                                context: context, now: now, workspaces: workspaces,
                                leading: showsTimeline(opens: opensTimeline(on: day, at: now, past: nil)) ? 66 : 20,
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
        PlanDayButtons(shown: $shown, now: now, isNarrow: isNarrow) {
            // Today and a later day open on the timeline, and an earlier day as `opensTimeline` says.
            picksList = shown.canPlan(at: now, in: .current) ? false : nil
        }
        TimelineListSwitch(
            showsList: Binding(
                get: { !showsTimeline(opens: opensTimeline(on: shownDay(at: now), at: now, past: past)) },
                set: { picksList = $0 },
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

    /// The day `day` at `now`: its timeline, with `past` for an earlier day,
    /// or its list.
    @ViewBuilder
    private func content(day: Date, now: Date, past: PastDay?) -> some View {
        // A failed read shows a note instead of the list; the log has the reason.
        if let log = log(of: day, at: now) {
            let tally = RangeTotals.tally([log])
            let pastPlan = past.flatMap { past in
                showsTimeline(opens: past.compares(log, at: now)) ? past.view(of: log, at: now) : nil
            }
            Group {
                if let plan = past == nil ? todayPlan(of: log, at: now) : nil {
                    plan
                } else if let pastPlan {
                    pastPlan
                } else if log.items.isEmpty {
                    // As in Week and Month, an empty day shows the note alone.
                    ContentUnavailableView(
                        "Nothing tracked",
                        systemImage: "clock",
                        description: Text("Add an entry by hand with the + button."),
                    )
                } else {
                    List {
                        // In the list, so a day with many projects scrolls as one.
                        RangeTable(totals: tally.totals, total: tally.total)
                            .padding(.top, 8)
                            .padding(.bottom, 20)
                            .listRowSeparator(.hidden)
                        Section {
                            ForEach(log.items) { item in
                                Button {
                                    form = .edit(item.entry)
                                } label: {
                                    EntryRow(item: item)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .listRowSeparatorTint(Color.line)
                                .contextMenu { entryMenu(item.entry) }
                            }
                        } header: {
                            EntryColumns.header
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationSubtitle(daySubtitle(of: day, now: now))
        } else {
            ContentUnavailableView("The entries could not be read", systemImage: "exclamationmark.triangle")
        }
    }

    /// The plan of today or a later day of `log` on its timeline at `now`,
    /// unless the list shows, or `nil`. Also `nil` once the reason it could
    /// not be read is logged.
    private func todayPlan(of log: DayLog, at now: Date) -> TodayPlan? {
        let meetings = meetings(on: log.day)
        let hours = countdown?.workingHours.hours ?? .standard
        do {
            let planning = try PlanningDay(meetings, workingHours: hours, in: context, now: now)
            guard showsTimeline(opens: calendars?.today != nil || !planning.plan.isEmpty) else { return nil }
            let timeline = try DayTimeline(
                day: log.day, entries: log.items, meetings: meetings,
                choices: calendars?.choices ?? CalendarChoices([]), in: context, now: now, calendar: .current,
                workingHours: hours,
            )
            return TodayPlan(
                timeline: timeline, planning: planning, now: now, workspaces: workspaces, context: context,
                fixedTime: fixedTime, addMeeting: add,
            ) {
                picksList = false
                planChanges += 1
                onChange()
            }
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read the day's plan: \(error.localizedDescription)")
            return nil
        }
    }

    /// Takes `meeting` as meeting entries now, in the workspace `workspaceID`.
    private func add(_ meeting: CalendarEvent, in workspaceID: UUID) {
        do {
            try TimerEngine(context: context).take(meeting, in: workspaceID, at: fixedTime ?? .now)
        } catch {
            // The error alone, never the meeting's title.
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not add a meeting: \(error.localizedDescription)")
        }
        onChange()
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

    /// The active workspaces, in their order, that "Add as meeting" offers for
    /// a calendar with none, or none once the reason they could not be read is logged.
    var workspaces: [Workspace] {
        do {
            return try WorkspaceRoster(context: context).activeWorkspaces()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read the workspaces: \(error.localizedDescription)")
            return []
        }
    }

    /// An entry's context menu: Edit…, Split… and Delete….
    @ViewBuilder
    func entryMenu(_ entry: TimeEntry) -> some View {
        Button("Edit…") { form = .edit(entry) }
        Button("Split…") { splitting = entry }
            .disabled(EntryEditor.isNoteOnly(entry) || EntryEditor.splitTimes(for: entry, calendar: .current) == nil)
        Button("Delete…", role: .destructive) { deleting = entry }
            .disabled(EntryEditor.isNoteOnly(entry))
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

    /// Whether the day that holds `day` has a planned block or break at
    /// `now`. A plan that cannot be read has none, and ``todayPlan(of:at:)``
    /// logs why.
    func hasPlan(on day: Date, at now: Date) -> Bool {
        (try? DayPlan(meetings(on: day), in: context, now: now))?.isEmpty == false
    }

    /// Whether the day that holds `day` opens on its timeline at `now`: an
    /// earlier day, `past`, while its plan compares, and another day while a
    /// calendar counts or it `hasPlan`.
    func opensTimeline(on day: Date, at now: Date, past: PastDay?) -> Bool {
        guard let past else { return calendars?.today != nil || hasPlan(on: day, at: now) }
        return log(of: day, at: now).map { past.compares($0, at: now) } ?? false
    }

    /// Whether the timeline shows: as chosen with the switch, otherwise when the day `opens` on it.
    func showsTimeline(opens: Bool) -> Bool {
        picksList.map(!) ?? opens
    }
}

#Preview {
    if let container = ModelContainer.sample {
        DayView(context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), onChange: {})
            .frame(width: 700, height: 400)
    }
}
