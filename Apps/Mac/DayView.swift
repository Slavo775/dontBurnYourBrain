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
/// block, otherwise on the list, as before the plan. Its title names the
/// shown day, see ``dayTitle(of:now:)``.
struct DayView: View {
    let context: ModelContext
    let fixedTime: Date?
    let isHistory: Bool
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
    /// The later day Today plans, from its midnight, or `nil` for today.
    @State private var laterDay: Date?
    /// The meetings of ``laterDay``, see ``LaterMeetings``.
    @State private var laterMeetings: MeetingDay?
    /// Counts the changes of the plan, so Today draws a change at once.
    @State private var planChanges = 0
    /// Whether the day is too narrow for the header's words, see ``TimelineListSwitch``.
    @State private var isNarrow = false

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(Countdown.self) private var countdown: Countdown?

    /// Today with no `historyDay`, otherwise History on that day.
    init(context: ModelContext, fixedTime: Date?, historyDay: Binding<Date>?, onChange: @escaping () -> Void) {
        self.context = context
        self.fixedTime = fixedTime
        isHistory = historyDay != nil
        self.onChange = onChange
        _historyDay = historyDay ?? .constant(DayLog.day(before: fixedTime ?? .now, calendar: .current))
    }

    private var now: Date {
        fixedTime ?? .now
    }

    var body: some View {
        // Every second, so the running entry and the totals count up.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = fixedTime ?? timeline.date
            let day = isHistory ? historyDay : shownDay(at: now)
            content(day: day, now: now)
                .navigationTitle(isHistory ? Text("History") : dayTitle(of: day, now: now))
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !isHistory {
                        // Past the timeline's 20 pt and its 46 pt gutter of hours, as its items.
                        TimeOffBands(
                            context: context, now: now, workspaces: workspaces,
                            leading: showsTimeline(hasPlan: hasPlan(on: day, at: now)) ? 66 : 20,
                            laterDay: isLater(day, than: now) ? meetings(on: day) : nil,
                        )
                    }
                }
        }
        // A change of the plan moves its blocks at once, and smoothly.
        .animation(.snappy, value: planChanges)
        .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { isNarrow = $0 }
        .modifier(LaterMeetings(day: laterDay, meetings: $laterMeetings))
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
                PlanDayButtons(laterDay: $laterDay, now: now, isNarrow: isNarrow) {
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
                                .contextMenu {
                                    Button("Edit…") { form = .edit(item.entry) }
                                    Button("Split…") { splitting = item.entry }
                                        .disabled(
                                            EntryEditor.isNoteOnly(item.entry)
                                                || EntryEditor.splitTimes(for: item.entry, calendar: .current) == nil,
                                        )
                                    Button("Delete…", role: .destructive) { deleting = item.entry }
                                        .disabled(EntryEditor.isNoteOnly(item.entry))
                                }
                            }
                        } header: {
                            EntryColumns.header
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationSubtitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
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
            guard showsTimeline(hasPlan: !planning.plan.blocks.isEmpty) else { return nil }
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

    /// The meetings of the day that holds `day`, see ``MeetingDay/shown(on:today:later:)``.
    private func meetings(on day: Date) -> MeetingDay {
        .shown(on: day, today: calendars?.today, later: laterMeetings)
    }

    /// The log of `day` at `now`, or `nil` once the reason it could not be read is logged.
    private func log(of day: Date, at now: Date) -> DayLog? {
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
    private var workspaces: [Workspace] {
        do {
            return try WorkspaceRoster(context: context).activeWorkspaces()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read the workspaces: \(error.localizedDescription)")
            return []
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
    /// The day Today shows at `now`: the later day it plans, or today.
    func shownDay(at now: Date) -> Date {
        laterDay.flatMap { isLater($0, than: now) ? $0 : nil } ?? now
    }

    /// Whether the day that holds `day` has a planned block at `now`. A plan
    /// that cannot be read has none, and ``todayPlan(of:at:)`` logs why.
    func hasPlan(on day: Date, at now: Date) -> Bool {
        (try? DayPlan(meetings(on: day), in: context, now: now))?.blocks.isEmpty == false
    }

    /// Whether Today shows the timeline: as chosen with its switch, otherwise
    /// while a calendar counts or the shown day `hasPlan`.
    func showsTimeline(hasPlan: Bool) -> Bool {
        picksList.map(!) ?? (calendars?.today != nil || hasPlan)
    }
}

/// One entry's part of the day: time range, workspace, kind, length and note.
private struct EntryRow: View {
    let item: DayLog.Item

    var body: some View {
        HStack(spacing: EntryColumns.spacing) {
            (item.isRunning ? Text("\(timeOfDay(item.start))–now") : Text(verbatim: timeRange(item.start, item.end)))
                .monospacedDigit()
                .frame(width: EntryColumns.time, alignment: .leading)
            Group {
                if let workspace = item.entry.workspace {
                    WorkspaceName(workspace: workspace)
                }
            }
            .frame(width: EntryColumns.workspace, alignment: .leading)
            Text(item.entry.kind.name)
                .foregroundStyle(Color.muted)
                .frame(width: EntryColumns.kind, alignment: .leading)
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(item.counts ? Color.ink : Color.muted)
                .frame(width: EntryColumns.length, alignment: .trailing)
            Text(item.entry.note)
                .lineLimit(1)
                .foregroundStyle(Color.muted)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 30)
    }
}

/// The list's column widths and its header, after the prototype's History table.
private enum EntryColumns {
    static let spacing: CGFloat = 16
    static let time: CGFloat = 130
    static let workspace: CGFloat = 130
    static let kind: CGFloat = 70
    static let length: CGFloat = 50

    static var header: some View {
        HStack(spacing: spacing) {
            Text("Time").frame(width: time, alignment: .leading)
            Text("Workspace").frame(width: workspace, alignment: .leading)
            Text("Kind").frame(width: kind, alignment: .leading)
            Text("Length").frame(width: length, alignment: .trailing)
            Text("Note")
            Spacer(minLength: 0)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.muted)
    }
}

/// A workspace's dot and name.
struct WorkspaceName: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(workspace.color.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(workspace.name.shownName)
                .lineLimit(1)
        }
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
