import DontBurnCore
import SwiftData
import SwiftUI

// Today's list: the same day as its timeline, as rows in the columns of
// ``EntryColumns``, see ``DayList``. Entries keep Edit, Split and Delete.
// Today's and a later day's planned blocks and breaks open their form, and
// free time the form of a new item, as on the timeline. A planned block
// that takes one opens the form of a new item inside it, which splits it,
// and ⌘Z puts it back, as on the timeline. A meeting has its
// button, menu, keys and VoiceOver actions as on the timeline, on any day:
// "Add as meeting", "Count for Acme" and "Remove from tracked time", and
// "Not going", "Not going to any" and "Going after all", taken by the
// window's ``MeetingActions``. A meeting he is not going to is faded. The
// running block, time off and a past day's plan are read only.

/// The shown day as a list: the totals while the day has entries, then its
/// rows in time order, or one line for a day with nothing but free time, or
/// a line over its entries alone when it could not be read whole, see
/// ``DayList/unread``.
/// ↑ and ↓ choose a row, Return or Space opens it or takes a meeting's step,
/// and Delete removes it or asks to remove a meeting from tracked time, or
/// marks it "Not going", and ⇧Delete "Not going to any", as
/// ``DayList/action(_:on:)`` says. L on an entry opens Time review on its
/// row where the day's review offers "Log to KEY…", and on an added meeting
/// on the row of its first piece, see ``DayList/log(on:in:)`` and
/// ``DayReview``. I on a planned block, its "Insert here…" and VoiceOver's
/// "Insert…" open the form of a new item inside it, see
/// ``DayList/insert(on:now:)``. The list takes the focus when it shows, so
/// the keys work with Keyboard navigation off too. VoiceOver reads each row
/// as its timeline item, with the same actions.
struct DayListView: View {
    let list: DayList
    /// The day's entries, whose totals stand above the rows.
    let log: DayLog
    /// The plan of today or a later day, which its forms change, or `nil`
    /// for an earlier day, whose plan is read only.
    let planning: PlanningDay?
    let now: Date
    let context: ModelContext
    let fixedTime: Date?
    let entries: EntryActions
    /// Called after each change of the plan he asks for, done or refused.
    let onPlan: () -> Void

    @Environment(Countdown.self) private var countdown: Countdown?
    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(\.meetingActions) private var meetingActions
    /// The shown day's review, which marks an entry "logged" and offers "Log to KEY…".
    @Environment(\.dayReview) var dayReview
    /// The window's, where ⌘Z, Edit ▸ Undo, finds an insert to undo.
    @Environment(\.undoManager) private var undoManager
    @State private var chosen: DayList.Row.ID?
    /// The open form, of a planned item or of a new one, or `nil`.
    @State private var form: PlannedBlockForm.Subject?
    /// Why the plan refused a removal or an undo, or `nil`.
    @State private var refusal: String?
    /// What an insert's undo is registered on, as on the timeline. The list
    /// chooses with `chosen`, never with it.
    @State private var undoTarget = PlanChoice()
    /// Whether the rows are narrower than ``EntryColumns/wideFrom``, so each takes two lines.
    @State private var isNarrow = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if let empty = list.empty {
                // One quiet line, in the middle of the page under the day's heading.
                Text(verbatim: emptyLine(empty))
                    .foregroundStyle(Color.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                rows
            }
        }
        // A row chosen on another day is not chosen on this one, and no refusal of the day before
        // stays, nor an insert's undo, so ⌘Z never changes the plan out of sight, as on the timeline.
        .onDisappear { undoManager?.removeAllActions(withTarget: undoTarget) }
        .onChange(of: list.bounds.start) {
            undoManager?.removeAllActions(withTarget: undoTarget)
            chosen = nil
            refusal = nil
        }
        .sheet(item: $form) { subject in
            if let planning {
                PlannedBlockForm(
                    subject: subject, planning: planning, context: context, fixedTime: fixedTime,
                    lastBreakMinutes: countdown?.lastBreakMinutes,
                    add: { draft in
                        // As the timeline's form: Add splits the planned blocks in the way, as its title
                        // says, and ⌘Z puts them back.
                        let insertion = try DayPlanner(context: context)
                            .insert(draft, on: planning.plan.day, now: fixedTime ?? .now)
                        chosen = DayList.chosen(afterAdding: insertion)
                        undoManager?.registerInsert(insertion, on: undoTarget) { change in
                            act { planner, now in
                                let undo = Result { try change(planner, now) }
                                chosen = DayList.chosen(afterUndo: undo, from: chosen)
                                try undo.get()
                            }
                        }
                    },
                    onChange: onPlan,
                )
            }
        }
    }

    private var rows: some View {
        List(selection: $chosen) {
            if let unread = list.unread {
                PlanRefusalLine(unread)
                    .padding(.top, 8)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
            if !log.items.isEmpty {
                // In the list, so a day with many projects scrolls as one.
                let tally = RangeTotals.tally([log])
                RangeTable(totals: tally.totals, total: tally.total)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
            // A day of entries alone may have none, and then its line stands alone.
            if !list.rows.isEmpty {
                Section {
                    ForEach(list.rows) { row in
                        rowView(row)
                            .listRowSeparatorTint(Color.line)
                            .tag(row.id)
                    }
                } header: {
                    EntryColumns.header(isNarrow: $isNarrow)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // The day's heading has no background, so rows that scroll up would stand behind it,
        // as the timeline's hours would. They stop at its edge instead.
        .clipped()
        // With Keyboard navigation off Tab never leaves the sidebar, so the list takes the focus when
        // it shows, as the timeline does.
        .focused($isFocused)
        .onAppear { isFocused = true }
        // As on the timeline: one line at the bottom, until the next change or day.
        .overlay(alignment: .bottom) {
            if planning != nil {
                PlanLine(refusal: refusal, now: now) {
                    act { _, _ in try calendars?.undoPlanAdjustment() }
                }
            } else if let refusal {
                PlanRefusalLine(reason: refusal)
            }
        }
        .onKeyPress(keys: [.return, .space], phases: .down) { _ in
            press(.open, on: chosen) ? .handled : .ignored
        }
        // ⇧Delete first, which marks a repeating meeting "Not going to any". Elsewhere it is Delete.
        .onKeyPress(keys: [.delete, KeyEquivalent("\u{7F}"), .deleteForward], phases: .down) { key in
            guard key.modifiers.contains(.shift) else { return .ignored }
            return press(.removeSeries, on: chosen) ? .handled : .ignored
        }
        .onDeleteCommand { press(.remove, on: chosen) }
        .onKeyPress(keys: [KeyEquivalent("l"), KeyEquivalent("L")], phases: .down, action: logChosen)
        .onKeyPress(keys: [KeyEquivalent("i"), KeyEquivalent("I")], phases: .down) { key in
            // ⌘ keys pass on.
            guard !key.modifiers.contains(.command) else { return .ignored }
            return insert(on: chosen) ? .handled : .ignored
        }
    }

    /// `row` with what it takes: a click on an entry, a planned item or free
    /// time, which an entry's context menu, free time's VoiceOver actions and
    /// a planned block's Insert add to, and on a meeting that offers a step its button, with the same
    /// context menu and VoiceOver actions as on the timeline.
    @ViewBuilder
    private func rowView(_ row: DayList.Row) -> some View {
        switch row.kind {
        case let .item(item):
            if case let .entry(entry) = item.kind {
                let log = dayReview?.entryLog(for: item)
                button(row) {
                    EntryRow(item: entry, isLogged: log?.isLogged == true, isNarrow: isNarrow)
                }
                .accessibilityActions {
                    if let log, let dayReview {
                        dayReview.logButton(log)
                    }
                }
                .contextMenu { entryMenu(entry.entry, log: log) }
            } else {
                meetingRow(row, item: item)
            }
        case .planned:
            let block = list.blockTakingInsert(on: row, now: now)
            button(row) {
                DayListRow(row: row, now: now, adding: nil, isNarrow: isNarrow)
            }
            .modifier(InsertMenu(block: block) { _ in insert(on: row.id) })
            .accessibilityActions {
                if block != nil {
                    Button("Insert…") { insert(on: row.id) }
                }
            }
        case .free:
            button(row) {
                DayListRow(row: row, now: now, adding: nil, isNarrow: isNarrow)
            }
            .accessibilityActions {
                // SwiftUI hands these actions to the accessibility API last first,
                // so the reversed order reads "Add block…" first.
                Button("Add break…") { press(.addBreak, on: row.id) }
                Button("Add block…") { press(.open, on: row.id) }
            }
        case let .offHours(off):
            DayListRow(row: row, now: now, adding: nil, isNarrow: isNarrow)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenLabel(of: row))
                .listRowBackground(Hatching(color: off.workspace?.color.color ?? Color.muted))
        case .pastPlanned:
            DayListRow(row: row, now: now, adding: nil, isNarrow: isNarrow)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenLabel(of: row))
        }
    }

    /// `label` as a plain button that opens `row`, read by VoiceOver as one element.
    private func button(_ row: DayList.Row, @ViewBuilder label: () -> some View) -> some View {
        Button {
            press(.open, on: row.id)
        } label: {
            label()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // On the button itself, so it stays one element that VoiceOver can press.
        .accessibilityLabel(spokenLabel(of: row))
    }

    /// Takes `intent` on the row `id`, as ``DayList/attendance(_:on:)`` and
    /// ``DayList/action(_:on:)`` say, and returns whether it did anything.
    @discardableResult
    private func press(_ intent: DayList.Intent, on id: DayList.Row.ID?) -> Bool {
        if let (attendance, meeting) = list.attendance(intent, on: id) {
            chosen = id
            meetingActions?.mark(attendance, meeting)
            return true
        }
        guard let action = list.action(intent, on: id) else { return false }
        take(action, on: id)
        return true
    }

    /// Opens the form of a new item inside the planned block of the row
    /// `id`, as "Insert here…", I and "Insert…" ask, see
    /// ``DayList/insert(on:now:)``, and returns whether it did. The row is
    /// chosen first, so the keys go on from it.
    @discardableResult
    private func insert(on id: DayList.Row.ID?) -> Bool {
        guard let item = list.insert(on: id, now: fixedTime ?? .now) else { return false }
        take(.add(item), on: id)
        return true
    }

    /// Takes `action` on the row `id`, choosing the row ``DayList/chosen(after:on:)`` says.
    private func take(_ action: DayList.Action, on id: DayList.Row.ID?) {
        chosen = DayList.chosen(after: action, on: id)
        switch action {
        case let .edit(entry): entries.edit(entry)
        case let .delete(entry): entries.delete(entry)
        case let .open(item): form = .edit(item)
        case let .remove(item): remove(item)
        case let .add(item): form = .new(item)
        case let .meeting(step, offer): meetingActions?.take(step, offer)
        }
    }

    /// Removes `item` from the plan.
    private func remove(_ item: PlannedItem) {
        act { planner, _ in
            switch item {
            case let .block(block), let .plannedBreak(block):
                try planner.remove(block)
            }
        }
    }

    /// Changes the plan through `change`, or says why the plan refused, in a
    /// line that VoiceOver reads out, as the timeline does.
    private func act(_ change: (DayPlanner, Date) throws -> Void) {
        do {
            try change(DayPlanner(context: context), fixedTime ?? .now)
            refusal = nil
        } catch {
            let reason = planRefusal(error)
            refusal = reason
            AccessibilityNotification.Announcement(reason).post()
        }
        onPlan()
    }

    /// The button of the meeting `row`, as on its timeline, see
    /// ``DayList/meetingOffer(on:)``, or `nil`, as without the window's
    /// ``MeetingActions``. Each step chooses the row first, so the keys go on
    /// from it, as on the timeline.
    private func adding(_ row: DayList.Row) -> AddMeeting? {
        guard let meetingActions, let offer = list.meetingOffer(on: row) else { return nil }
        return AddMeeting(offer, actions: meetingActions.choosing { _ in chosen = row.id })
    }

    /// An entry's context menu: Edit…, Split… and Delete…, then "Log to
    /// KEY…" where the day's review offers `log`.
    @ViewBuilder
    private func entryMenu(_ entry: TimeEntry, log: TimeReview.EntryLog?) -> some View {
        Button("Edit…") { entries.edit(entry) }
        Button("Split…") { entries.split(entry) }
            .disabled(EntryEditor.isNoteOnly(entry) || EntryEditor.splitTimes(for: entry, calendar: .current) == nil)
        Button("Delete…", role: .destructive) { entries.delete(entry) }
            .disabled(EntryEditor.isNoteOnly(entry))
        if let log, let dayReview {
            Divider()
            dayReview.logButton(log)
        }
    }

    /// Opens Time review on the row ``DontBurnCore/DayList/log(on:in:)``
    /// gives for the chosen row, as L asks, or leaves the key alone where the
    /// day's review offers nothing. ⌘ keys pass on.
    private func logChosen(_ key: KeyPress) -> KeyPress.Result {
        guard !key.modifiers.contains(.command), let dayReview,
              let log = list.log(on: chosen, in: dayReview.review)
        else { return .ignored }
        dayReview.open(log.row)
        return .handled
    }
}

private extension DayListView {
    /// The meeting or the running block of `row`, the timeline's `item`,
    /// with a meeting's button, marks, context menu and VoiceOver actions as
    /// on the timeline. Each chooses the row first, so the keys go on from it.
    func meetingRow(_ row: DayList.Row, item: DayTimeline.Item) -> some View {
        let offer = adding(row)
        let attendance = MeetingAttendance(item, actions: meetingActions?.choosing { _ in chosen = row.id })
        let logs = MeetingLogs(item, review: dayReview)
        return DayListRow(row: row, now: now, adding: offer, isNarrow: isNarrow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel(of: row))
            .accessibilityActions {
                if let attendance {
                    attendance.actions
                }
                if let logs {
                    logs.actions
                }
                if let offer {
                    offer.actions
                }
            }
            .meetingMenu(offer, attendance, logs)
            // A meeting of a workspace that is off, hatched as on the timeline. Its words say so too.
            .listRowBackground(item.isCounted ? nil : Hatching(color: item.barColor))
    }
}

/// The sample day as a list, with every sample calendar counted.
@MainActor
private func dayListPreview() -> some View {
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(now, in: .current, events: SampleData.meetings(on: now, in: .current), choices: counted)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    return ModelContainer.sample.flatMap { container -> DayListView? in
        let context = container.mainContext
        guard let log = try? DayLog(day: now, in: context, now: now, calendar: .current),
              let planning = try? PlanningDay(meetings, workingHours: .standard, in: context, now: now),
              let timeline = try? DayTimeline(
                  day: now, entries: log.items, meetings: meetings, choices: counted, in: context, now: now,
                  calendar: .current, workingHours: .standard,
              )
        else { return nil }
        return DayListView(
            list: DayList(timeline, planning: planning), log: log, planning: planning, now: now, context: context,
            fixedTime: now,
            entries: EntryActions(edit: { _ in }, split: { _ in }, delete: { _ in }), onPlan: {},
        )
    }
    .frame(width: 760, height: 560)
}

#Preview {
    dayListPreview()
}
