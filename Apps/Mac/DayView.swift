import DontBurnCore
import os
import SwiftData
import SwiftUI

/// One day's entries and totals, with Add, Edit, Split and Delete. Today, or
/// in History an earlier day chosen with a picker and previous and next.
/// Today plans the day, or a later one, on its timeline, see ``TodayPlan``
/// and ``PlanDayButtons``. A switch in its header, ``TimelineListSwitch``,
/// goes to the list and back.
/// It opens on the timeline while a calendar counts or the day has a planned
/// block, otherwise on the list, as before the plan. Its heading names the
/// shown day, see ``DayHeading``. In History, a day whose plan
/// compares, see ``PastPlan/compares``, opens on its timeline, read-only, see
/// ``HistoryPlanView``, with a switch of its own at its top, ``PastDaySwitch``.
/// Any other day shows as before the plan. History draws a past day once, and again after each save.
struct DayView: View {
    let context: ModelContext
    let fixedTime: Date?
    let isHistory: Bool
    /// The days History read, with their meetings and Out of office entries.
    let historyMeetings: [MeetingDay]
    let onChange: () -> Void

    /// The day shown in History. Today ignores it.
    @Binding private var historyDay: Date
    @State private var form: EntryForm.Mode?
    @State private var splitting: TimeEntry?
    @State private var deleting: TimeEntry?
    @State private var deleteError: EntryChangeError?
    /// Whether Today shows the list, as its switch chose, or `nil` until then, see
    /// ``showsTimeline(hasPlan:)``. A change of the plan chooses the timeline.
    @State private var picksList: Bool?
    /// The day Today shows and plans, today or a later one.
    @State private var shown = ShownDay()
    /// The meetings of the later day Today shows, see ``LaterMeetings``.
    @State private var laterMeetings: MeetingDay?
    /// Counts the changes of the plan, so Today draws a change at once.
    @State private var planChanges = 0
    /// Whether the day is too narrow for the header's words, see ``TimelineListSwitch``.
    @State private var isNarrow = false
    /// When the store last saved, so History, which does not tick, shows each change.
    @State private var savedAt = Date.distantPast

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(Countdown.self) private var countdown: Countdown?

    /// Today with no `historyDay`, otherwise History on that day, with the
    /// days it read in `historyMeetings`.
    init(
        context: ModelContext, fixedTime: Date?, historyDay: Binding<Date>?, historyMeetings: [MeetingDay] = [],
        onChange: @escaping () -> Void,
    ) {
        self.context = context
        self.fixedTime = fixedTime
        isHistory = historyDay != nil
        self.historyMeetings = historyMeetings
        self.onChange = onChange
        _historyDay = historyDay ?? .constant(DayLog.day(before: fixedTime ?? .now, calendar: .current))
    }

    private var now: Date {
        fixedTime ?? .now
    }

    var body: some View {
        // Every second, so the running entry and the totals count up. A day in
        // History is over, so it is drawn once, and again after each save.
        TimelineView(SteppedSchedule { isHistory ? nil : $0.addingTimeInterval(1) }) { timeline in
            // History reads the clock when it draws, after a save too.
            let now = fixedTime ?? (isHistory ? max(.now, savedAt) : timeline.date)
            let day = isHistory ? historyDay : shownDay(at: now)
            content(day: day, now: now)
                // The whole height, so the heading stays at the top over "Nothing tracked" too.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(isHistory ? Text("History") : dayTitle(of: day, now: now))
                // Today names its day once, large, in its heading, and the toolbar keeps its room for the buttons.
                .toolbar(removing: isHistory ? nil : .title)
                // Keeps the smallest window at 601 pt with the 210 pt sidebar, as the toolbar's title did.
                .frame(minWidth: isHistory ? nil : 391)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !isHistory {
                        VStack(spacing: 0) {
                            DayHeading(day: day, now: now)
                            // Past the timeline's 20 pt and its 46 pt gutter of hours, as its items.
                            TimeOffBands(
                                context: context, now: now, workspaces: workspaces,
                                leading: showsTimeline(hasPlan: hasPlan(on: day, at: now)) ? 66 : 20,
                                laterDay: shown.laterDay(at: now, in: .current).map(meetings(on:)),
                            )
                        }
                    } else if comparesHistoryDay(at: now) {
                        PastDaySwitch(showsList: Binding(get: { picksList == true }, set: { picksList = $0 }))
                    }
                }
        }
        // A change of the plan moves its blocks at once, and smoothly.
        .animation(.snappy, value: planChanges)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
        // Each day of History opens on its timeline when its plan compares.
        .onChange(of: historyDay) { picksList = nil }
        .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { isNarrow = $0 }
        .modifier(LaterMeetings(day: shown.laterDay(at: now, in: .current), meetings: $laterMeetings))
        .toolbar {
            if isHistory {
                ToolbarItemGroup {
                    Button("Previous day", systemImage: "chevron.left") {
                        historyDay = DayLog.day(before: historyDay, calendar: .current)
                    }
                    DatePicker(
                        "Day",
                        selection: Binding(
                            get: { historyDay },
                            set: { historyDay = Calendar.current.startOfDay(for: $0) },
                        ),
                        in: ...DayLog.day(before: now, calendar: .current),
                        displayedComponents: .date,
                    )
                    .labelsHidden()
                    Button("Next day", systemImage: "chevron.right") {
                        if let next = DayLog.earlierDay(after: historyDay, now: now, calendar: .current) {
                            historyDay = next
                        }
                    }
                    .disabled(DayLog.earlierDay(after: historyDay, now: now, calendar: .current) == nil)
                }
            }
            if !isHistory {
                // With no title in the toolbar, the buttons keep their place at its trailing edge.
                ToolbarSpacer(.flexible)
                PlanDayButtons(shown: $shown, now: now, isNarrow: isNarrow) {
                    picksList = false
                }
                TimelineListSwitch(
                    showsList: Binding(
                        get: { !showsTimeline(hasPlan: hasPlan(on: shownDay(at: now), at: now)) },
                        set: { picksList = $0 },
                    ),
                    isNarrow: isNarrow,
                )
            }
            ToolbarItem {
                Button("Add entry", systemImage: "plus") {
                    form = .add(day: isHistory ? historyDay : now)
                }
            }
        }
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

    @ViewBuilder
    private func content(day: Date, now: Date) -> some View {
        // A failed read shows a note instead of the list; the log has the reason.
        if let log = log(of: day, at: now) {
            let tally = RangeTotals.tally([log])
            Group {
                if let plan = todayPlan(of: log, at: now) {
                    plan
                } else if isHistory, picksList != true, let plan = pastDay.view(of: log, at: now) {
                    plan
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

    /// The plan of the shown day of `log` on its timeline at `now`, unless
    /// Today shows the list, or `nil`. Also `nil` once the reason it could
    /// not be read is logged.
    private func todayPlan(of log: DayLog, at now: Date) -> TodayPlan? {
        guard !isHistory else { return nil }
        let meetings = meetings(on: log.day)
        let hours = countdown?.workingHours.hours ?? .standard
        do {
            let planning = try PlanningDay(meetings, workingHours: hours, in: context, now: now)
            guard showsTimeline(hasPlan: !planning.plan.isEmpty) else { return nil }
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

    /// History's day, whose plan History compares with what happened.
    var pastDay: PastDay {
        PastDay(context: context, meetings: historyMeetings, workingHours: countdown?.workingHours.hours ?? .standard)
    }

    /// Whether History's day at `now` has a plan that compares, so its
    /// header has the Timeline/List switch.
    func comparesHistoryDay(at now: Date) -> Bool {
        guard isHistory, let log = log(of: historyDay, at: now) else { return false }
        return pastDay.compares(log, at: now)
    }

    /// The day Today shows at `now`: the later day it plans, or today.
    func shownDay(at now: Date) -> Date {
        shown.day(at: now, in: .current)
    }

    /// Whether the day that holds `day` has a planned block or break at
    /// `now`. A plan that cannot be read has none, and ``todayPlan(of:at:)``
    /// logs why.
    func hasPlan(on day: Date, at now: Date) -> Bool {
        (try? DayPlan(meetings(on: day), in: context, now: now))?.isEmpty == false
    }

    /// Whether Today shows the timeline: as chosen with its switch, otherwise
    /// while a calendar counts or the shown day `hasPlan`.
    func showsTimeline(hasPlan: Bool) -> Bool {
        picksList.map(!) ?? (calendars?.today != nil || hasPlan)
    }
}

#Preview {
    if let container = ModelContainer.sample {
        DayView(
            context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490),
            historyDay: nil, onChange: {},
        )
        .frame(width: 700, height: 400)
    }
}
