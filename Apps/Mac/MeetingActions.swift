import DontBurnCore
import os
import SwiftData
import SwiftUI

// What a meeting's button does: "Add as meeting", "Count for Acme" and
// "Remove from tracked time", on any day's timeline and in the panel's
// "Today". Which meeting offers what is ``MeetingOffers``'s rule. Nothing
// here writes to a calendar, and a log names the error alone, never a
// meeting's title.

/// A meeting's steps, which ``MeetingDesk`` hands to the day's timeline
/// through the environment.
struct MeetingActions {
    /// Takes the meeting as meeting entries in the workspace with that identifier.
    let add: (CalendarEvent, UUID) -> Void
    /// Counts the meeting toward the plan of the workspace with that identifier.
    let count: (CalendarEvent, UUID) -> Void
    /// Asks once, then removes the meeting from tracked time.
    let remove: (CalendarEvent) -> Void
    /// Asks in which workspace to add or count the meeting, for the keys,
    /// which have no menu to open.
    let ask: (MeetingStep, MeetingOffer) -> Void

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
        )
    }
}

@MainActor
extension MeetingActions {
    /// The steps on the store of `context` at the moment `now` gives: add
    /// and count at once, remove only after `confirm` asked about what it
    /// takes back, and the keys' question through `ask`. `onChange` follows
    /// each step he took, done or not.
    init(
        context: ModelContext, now: @escaping () -> Date, confirm: @escaping (TrackedMeeting) -> Void,
        ask: @escaping (MeetingStep, MeetingOffer) -> Void, onChange: @escaping () -> Void,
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
            add: { meeting, workspaceID in act("add a meeting") { try $0.take(meeting, in: workspaceID, at: now()) } },
            count: { meeting, workspaceID in
                act("count a meeting") { try $0.count(meeting, for: workspaceID, at: now()) }
            },
            remove: { meeting in
                do {
                    if let tracked = try TimerEngine(context: context).trackedTime(of: meeting, in: .current) {
                        confirm(tracked)
                    }
                } catch {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                        .error("Could not read a meeting's tracked time: \(error.localizedDescription)")
                }
            },
            ask: ask,
        )
    }

    /// Removes `tracked`'s meeting from tracked time, once he said yes, on
    /// the store of `context` at `now`, then calls `onChange`.
    static func remove(_ tracked: TrackedMeeting, context: ModelContext, at now: Date, onChange: () -> Void) {
        do {
            try TimerEngine(context: context).removeFromTrackedTime(tracked.meeting, at: now)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not remove a meeting from tracked time: \(error.localizedDescription)")
        }
        onChange()
    }
}

extension EnvironmentValues {
    /// The meeting steps of the window, or `nil` where meetings offer none.
    @Entry var meetingActions: MeetingActions?
}

/// Gives the content the window's ``MeetingActions`` on the store of
/// `context`, with the confirmation before "Remove from tracked time" and
/// the choice of a workspace the keys ask for.
struct MeetingDesk: ViewModifier {
    let context: ModelContext
    let fixedTime: Date?
    /// Called after each step he took, done or not.
    let onChange: () -> Void

    /// The meeting the confirmation asks about, or `nil`.
    @State private var removing: TrackedMeeting?
    /// The step and the meeting whose workspace the keys ask for, or `nil`.
    @State private var asking: Asking?

    private struct Asking {
        let step: MeetingStep
        let offer: MeetingOffer
    }

    func body(content: Content) -> some View {
        let actions = MeetingActions(
            context: context, now: { fixedTime ?? .now }, confirm: { removing = $0 },
            ask: { asking = Asking(step: $0, offer: $1) }, onChange: onChange,
        )
        content
            .environment(\.meetingActions, actions)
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
                    MeetingActions.remove(tracked, context: context, at: fixedTime ?? .now, onChange: onChange)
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
