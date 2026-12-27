import DontBurnCore
import os
import SwiftData
import SwiftUI

// What a meeting's button does: "Add as meeting", "Count for Acme" and
// "Remove from tracked time", on any day's timeline and in the panel's
// "Today", and its marks: "Not going", "Not going to any" and "Going after
// all". Which meeting offers what is ``MeetingOffers``'s rule. Nothing here
// writes to a calendar, and a log names the error alone, never a meeting's title.

/// A meeting's steps, which ``MeetingDesk`` hands to the day's timeline
/// through the environment.
struct MeetingActions {
    /// Asks how to take the meeting as meeting entries in the workspace with
    /// that identifier: in the form "Add as meeting", after the new-month
    /// prompt when its calendar needs the month's issue.
    let add: (CalendarEvent, UUID) -> Void
    /// Counts the meeting toward the plan of the workspace with that identifier.
    let count: (CalendarEvent, UUID) -> Void
    /// Asks once, then removes the meeting from tracked time.
    let remove: (CalendarEvent) -> Void
    /// Asks in which workspace to add or count the meeting, for the keys,
    /// which have no menu to open.
    let ask: (MeetingStep, MeetingOffer) -> Void
    /// Marks the meeting "Not going", "Not going to any" or "Going after all", at once.
    let mark: (Attendance, CalendarEvent) -> Void

    /// Takes `step` of `offer`: in its one workspace, or asks for one when it
    /// has a menu, or asks before removing.
    func take(_ step: MeetingStep, _ offer: MeetingOffer) {
        switch step {
        case .add, .count:
            guard let workspace = offer.workspace else { return ask(step, offer) }
            (step == .add ? add : count)(offer.meeting, workspace.id)
        case .remove:
            remove(offer.meeting)
        }
    }

    /// The same, each calling `choose` with the meeting first, so the
    /// timeline's keys go on from it.
    func choosing(_ choose: @escaping (CalendarEvent) -> Void) -> Self {
        Self(
            add: { choose($0); add($0, $1) }, count: { choose($0); count($0, $1) },
            remove: { choose($0); remove($0) }, ask: { choose($1.meeting); ask($0, $1) },
            mark: { choose($1); mark($0, $1) },
        )
    }
}

@MainActor
extension MeetingActions {
    /// The steps on the store of `context` at the moment `now` gives: add
    /// through the form that `form` shows for the meeting, its workspace and
    /// its calendar's issue for its month, or none, at once, or once he
    /// picked the month's issue in the new-month prompt that `prompt` shows,
    /// count at once, remove only after `confirm` asked about what it takes
    /// back, and the keys' question through `ask`. Nothing adds a meeting
    /// without the form. The marks go to `calendars`, on this Mac only, at
    /// once. `onChange` follows each step he took, done or not.
    init(
        context: ModelContext, calendars: CalendarConnection?, writesSince: Date?, now: @escaping () -> Date,
        confirm: @escaping (TrackedMeeting) -> Void, ask: @escaping (MeetingStep, MeetingOffer) -> Void,
        prompt: @escaping (MeetingsPicking) -> Void, form: @escaping (CalendarEvent, UUID, MeetingsIssue?) -> Void,
        onChange: @escaping () -> Void,
    ) {
        func act(_ doing: String, _ step: (TimerEngine) throws -> Void) {
            do {
                try step(TimerEngine(context: context))
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                    .error("Could not \(doing, privacy: .public): \(error.localizedDescription)")
            }
            onChange()
        }
        self.init(
            add: { meeting, workspaceID in
                let picking = MeetingsPicking.logging(
                    meeting, in: workspaceID, calendars: calendars, context: context,
                ) { issue in
                    form(meeting, workspaceID, issue)
                }
                if let picking {
                    prompt(picking)
                }
            },
            count: { meeting, workspaceID in
                act("count a meeting") { try $0.count(meeting, for: workspaceID, at: now()) }
            },
            remove: { meeting in
                do {
                    let engine = TimerEngine(context: context)
                    if let tracked = try engine.trackedTime(of: meeting, in: .current, writesSince: writesSince) {
                        confirm(tracked)
                    }
                } catch {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                        .error("Could not read a meeting's tracked time: \(error.localizedDescription)")
                }
            },
            ask: ask,
            mark: { attendance, meeting in
                do {
                    try calendars?.mark(attendance, meeting)
                } catch {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                        .error("Could not mark a meeting: \(error.localizedDescription)")
                }
                onChange()
            },
        )
    }

    /// Removes `tracked`'s meeting from tracked time, once he said yes, on
    /// the store of `context` at `now`, then sets the meetings he is not
    /// going to apart again in `calendars`, since a series mark now skips
    /// it, and calls `onChange`.
    static func remove(
        _ tracked: TrackedMeeting, context: ModelContext, calendars: CalendarConnection?, at now: Date,
        onChange: () -> Void,
    ) {
        do {
            try TimerEngine(context: context).removeFromTrackedTime(tracked.meeting, at: now)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not remove a meeting from tracked time: \(error.localizedDescription)")
        }
        do {
            try calendars?.reskip()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                .error("Could not read the meetings marked Not going: \(error.localizedDescription)")
        }
        onChange()
    }
}

extension EnvironmentValues {
    /// The meeting steps of the window, or `nil` where meetings offer none.
    @Entry var meetingActions: MeetingActions?
}

/// Gives the content the window's ``MeetingActions`` on the store of
/// `context`, with the confirmation before "Remove from tracked time", the
/// choice of a workspace the keys ask for, the new-month prompt and the form
/// "Add as meeting", see ``MeetingFormSheet``. The prompt and the form share
/// one sheet, so a pick in the prompt goes on to the form.
struct MeetingDesk: ViewModifier {
    let context: ModelContext
    let fixedTime: Date?
    /// Called after each step he took, done or not.
    let onChange: () -> Void

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(\.trackers) private var trackers

    /// The meeting the confirmation asks about, or `nil`.
    @State private var removing: TrackedMeeting?
    /// The step and the meeting whose workspace the keys ask for, or `nil`.
    @State private var asking: Asking?
    /// The new-month prompt that waits for his pick, or the form, or `nil`.
    @State private var sheet: Sheet?

    private struct Asking {
        let step: MeetingStep
        let offer: MeetingOffer
    }

    private enum Sheet: Identifiable {
        case prompt(MeetingsPicking)
        case form(MeetingAdding)

        var id: UUID {
            switch self {
            case let .prompt(picking): picking.id
            case let .form(adding): adding.id
            }
        }
    }

    /// The window's steps, which ask through the dialogs and the sheet here.
    private var actions: MeetingActions {
        MeetingActions(
            context: context, calendars: calendars, writesSince: trackers?.writesTime.since,
            now: { fixedTime ?? .now }, confirm: { removing = $0 },
            ask: { asking = Asking(step: $0, offer: $1) }, prompt: { sheet = .prompt($0) },
            form: { meeting, workspaceID, issue in
                sheet = .form(MeetingAdding(
                    meeting, in: workspaceID, calendarIssue: issue, context: context,
                    keepsTime: { trackers?.keepsTime($0) == true }, now: fixedTime ?? .now,
                ))
            },
            onChange: onChange,
        )
    }

    func body(content: Content) -> some View {
        content
            .environment(\.meetingActions, actions)
            // A pick in the prompt closes it and opens the form, a new item, which takes its place.
            .sheet(item: $sheet, content: sheetContent)
            .confirmationDialog(
                "Remove from tracked time?",
                isPresented: Binding(get: { removing != nil }, set: {
                    if !$0 {
                        removing = nil
                    }
                }),
                presenting: removing,
            ) { tracked in
                Button("Remove", role: .destructive) {
                    MeetingActions.remove(
                        tracked, context: context, calendars: calendars, at: fixedTime ?? .now, onChange: onChange,
                    )
                }
            } message: { tracked in
                Text(removalMessage(tracked))
            }
            .confirmationDialog(
                asking?.step == .count
                    ? Text("Count for which workspace?") : Text("Add as meeting in which workspace?"),
                isPresented: Binding(get: { asking != nil }, set: {
                    if !$0 {
                        asking = nil
                    }
                }),
                presenting: asking,
            ) { asking in
                ForEach(asking.offer.choices) { workspace in
                    Button(workspace.name.shownName) {
                        (asking.step == .count ? actions.count : actions.add)(asking.offer.meeting, workspace.id)
                    }
                }
                // Without it macOS adds "OK", which reads as a choice.
                Button("Cancel", role: .cancel) {}
            } message: { asking in
                // The keys chose the meeting, so the question names it, as the remove confirmation does.
                let meeting = asking.offer.meeting
                Text("\(meeting.title.shownName) from \(timeOfDay(meeting.start)) to \(timeOfDay(meeting.end))")
            }
    }

    /// The new-month prompt, whose pick goes on to the form, or the form.
    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case let .prompt(picking):
            MeetingsIssueSheet(picking: picking, trackers: trackers, context: context) { self.sheet = nil }
        case let .form(adding):
            MeetingFormSheet(adding: adding, context: context) { note, issue in
                add(adding, note: note, issue: issue)
            }
        }
    }

    /// Takes `adding`'s meeting as meeting entries, once he said Add in its
    /// form, with `note` and `issue`, see
    /// ``DontBurnCore/TimerEngine/take(_:in:issue:note:at:)``, and calls `onChange`.
    private func add(_ adding: MeetingAdding, note: String, issue: MeetingsIssue?) {
        do {
            try TimerEngine(context: context).take(
                adding.meeting, in: adding.workspaceID, issue: issue, note: note, at: fixedTime ?? .now,
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not add a meeting: \(error.localizedDescription)")
        }
        onChange()
    }
}

/// A meeting's marks, see ``DayTimeline/Item/attendances``: "Not going" and
/// "Not going to any", or "Going after all" on a meeting he is not going
/// to, each at once, with no question, as its context menu, its VoiceOver
/// actions and the panel's "⋯" offer them beside its steps.
@MainActor
struct MeetingAttendance {
    let attendances: [Attendance]
    let mark: (Attendance) -> Void

    /// The marks `item` offers, taken by `actions`, or `nil` when it offers none.
    init?(_ item: DayTimeline.Item, actions: MeetingActions?) {
        guard let actions, case let .meeting(meeting) = item.kind, !item.attendances.isEmpty else { return nil }
        attendances = item.attendances
        mark = { actions.mark($0, meeting) }
    }

    /// What Return and VoiceOver's press take on a meeting he is not going
    /// to: "Going after all". `nil` on any other.
    var press: (() -> Void)? {
        attendances.contains(.goingAfterAll) ? { mark(.goingAfterAll) } : nil
    }

    /// The marks as menu items, in their order.
    var menuItems: some View {
        ForEach(attendances, id: \.self) { attendance in
            Button(attendance.title) { mark(attendance) }
        }
    }

    /// The same, as VoiceOver's actions on the item.
    var actions: some View {
        // SwiftUI hands these actions to the accessibility API last first, so they are written in reverse.
        ForEach(attendances.reversed(), id: \.self) { attendance in
            Button(attendance.title) { mark(attendance) }
        }
    }
}

extension Attendance {
    /// What the menu and VoiceOver call it.
    var title: LocalizedStringKey {
        switch self {
        case .notGoing: "Not going"
        case .notGoingToAny: "Not going to any"
        case .goingAfterAll: "Going after all"
        }
    }
}

/// What the confirmation before "Remove from tracked time" says of
/// `tracked`: the meeting by its title, its time and workspace, what
/// happens to its time, and when a worklog was sent, that the tracker keeps
/// it. It names the meeting, so it is shown only, never logged.
func removalMessage(_ tracked: TrackedMeeting) -> String {
    let title = tracked.meeting.title.shownName
    let from = timeOfDay(tracked.meeting.start), until = timeOfDay(tracked.meeting.end)
    let what = tracked.workspace.map {
        String(localized: "“\(title)” from \(from) to \(until) in \($0.name.shownName) is not tracked any longer.")
    } ?? String(localized: "“\(title)” from \(from) to \(until) is not tracked any longer.")
    let rest = String(
        localized: "Any time it took from a block becomes work in that block again. The calendar does not change.",
    )
    guard tracked.wasSent else { return "\(what) \(rest)" }
    let sent = String(
        localized: "Part of it was already sent as a worklog, and nothing is taken back from the tracker.",
    )
    return "\(what) \(rest) \(sent)"
}

/// The question before a meeting leaves tracked time, in place of the
/// panel's "Today", drawn like the panel's other questions, see
/// ``MeetingQuestionView``: a title, what it takes back, muted, and two
/// outlined rows with no keys, Remove and Cancel.
struct PanelRemoveQuestion: View {
    let tracked: TrackedMeeting
    let remove: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Remove from tracked time?")
                    .font(.system(size: 15, weight: .semibold))
                Text(removalMessage(tracked))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            QuestionRow(title: "Remove", effect: "not tracked any longer", action: remove)
            QuestionRow(title: "Cancel", effect: "nothing changes", action: cancel)
        }
        .padding(.vertical, 5)
    }
}
