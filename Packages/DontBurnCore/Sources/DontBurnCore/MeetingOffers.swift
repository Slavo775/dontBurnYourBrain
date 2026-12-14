import Foundation
import SwiftData

/// What a meeting's button does, on Today's timeline, in its list and in the
/// panel's "Today".
public enum MeetingStep: Sendable {
    /// "Add as meeting": a meeting that is over and not tracked becomes
    /// meeting entries, see ``TimerEngine/take(_:in:issue:note:at:)``.
    case add
    /// "Count for Acme": a meeting that has not started counts toward a
    /// workspace's plan, see ``TimerEngine/count(_:for:at:)``.
    case count
    /// "Remove from tracked time": an added meeting or a counted one is
    /// taken back after one confirmation, see ``TimerEngine/removeFromTrackedTime(_:at:)``.
    case remove
}

/// What one meeting that counts offers at a moment. See ``MeetingOffers``.
public struct MeetingOffer {
    /// The meeting, with its current times.
    public let meeting: CalendarEvent
    /// What its button does, or `nil` for none: add while it is not
    /// tracked, else count while it can be counted, else remove while there
    /// is something to take back. Remove is offered beside add too, by
    /// ``canRemove``, only not as the button.
    public let step: MeetingStep?
    /// The one workspace ``step`` adds or counts in, a button, or `nil` for
    /// a menu of ``choices``. To add, its slot's workspace, else its
    /// calendar's. To count, its calendar's.
    public let workspace: Workspace?
    /// The workspaces the menu offers, in the order of Settings, Workspaces.
    /// To add, the active ones. To count, its calendar's, or for a calendar
    /// with none, every active one that is not off during the meeting.
    /// Empty to remove and for none.
    public let choices: [Workspace]
    /// The workspace a meeting slot counts it for, see ``MeetingSlots``, or `nil`.
    public let countedFor: Workspace?
    /// Whether meeting entries carry its key, so it was added.
    public let isAdded: Bool

    /// Whether "Remove from tracked time" takes something back: it was
    /// added, or a slot counts it.
    public var canRemove: Bool {
        isAdded || countedFor != nil
    }

    /// What Return takes on the chosen meeting, on the timeline and in its
    /// list: its button's add or count, or `nil` when its button removes,
    /// which only Delete asks for, or it offers nothing.
    public var stepOnReturn: MeetingStep? {
        step == .remove ? nil : step
    }

    /// What Delete takes on the chosen meeting: remove from tracked time
    /// once that takes something back, see ``canRemove``, otherwise `nil`.
    public var stepOnDelete: MeetingStep? {
        canRemove ? .remove : nil
    }

    /// The marks its menu, its VoiceOver actions and its keys offer: "Not
    /// going", and "Not going to any" too for a meeting that repeats, see
    /// ``CalendarEvent/seriesKey``. None for a meeting with no key, nor for
    /// one added or counted, see ``canRemove``, until it is removed from
    /// tracked time, since tracked wins.
    public var attendances: [Attendance] {
        guard !meeting.key.isEmpty, !canRemove else { return [] }
        return meeting.seriesKey.map { !$0.isEmpty } == true ? [.notGoing, .notGoingToAny] : [.notGoing]
    }

    /// What Delete marks on the chosen meeting when it takes nothing back,
    /// see ``stepOnDelete``: "Not going", or `nil` when it is not offered.
    public var attendanceOnDelete: Attendance? {
        stepOnDelete == nil && attendances.contains(.notGoing) ? .notGoing : nil
    }

    /// What ⇧Delete marks on the chosen meeting: "Not going to any" on one
    /// that repeats, or `nil` when it is not offered.
    public var attendanceOnShiftDelete: Attendance? {
        attendances.contains(.notGoingToAny) ? .notGoingToAny : nil
    }
}

/// What each meeting of one day that counts offers at a moment: "Add as
/// meeting", "Count for Acme" and "Remove from tracked time".
///
/// The same rules on every day, past, today and later. A meeting that is
/// over and not tracked, see ``TimerEngine/offers(_:at:)``, offers "Add as
/// meeting", in its slot's workspace when a slot counts it. One that has not
/// started, later today too, offers "Count for" until a slot counts it or it
/// is added. One under way offers neither, and a slot keeps counting it. An
/// added meeting and a counted one offer "Remove from tracked time". A
/// meeting that is not counted, as one of a workspace that is off, offers
/// nothing, and neither does one with no key. With no calendar there is no
/// meeting, so nothing is offered and no slot counts.
public struct MeetingOffers {
    /// One offer per meeting that counts, in the day's order.
    public let offers: [MeetingOffer]

    /// What the meetings of `timeOff`'s day that count, see
    /// ``TimeOffDay/counts(_:)``, offer at `now`, read from `context`.
    public init(_ timeOff: TimeOffDay, in context: ModelContext, now: Date) throws {
        let day = timeOff.day
        let counted = day.meetings.filter(timeOff.counts)
        guard !counted.isEmpty else {
            offers = []
            return
        }
        let engine = TimerEngine(context: context)
        let slots = try MeetingSlots(day, in: context)
        let workspaces = try Dictionary(
            context.fetch(FetchDescriptor<Workspace>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first },
        )
        let active = try WorkspaceRoster(context: context).activeWorkspaces()
        offers = try counted.map { meeting in
            let calendarWorkspace = day.choices.workspaceID(of: meeting).flatMap { workspaces[$0] }
            let countedFor = slots.workspace(for: meeting)
            let isAdded = try !meeting.key.isEmpty && engine.isTaken(meeting)
            if try engine.offers(meeting, at: now) {
                return MeetingOffer(
                    meeting: meeting, step: .add, workspace: countedFor ?? calendarWorkspace, choices: active,
                    countedFor: countedFor, isAdded: isAdded,
                )
            }
            let countChoices = meeting.start > now && !meeting.key.isEmpty && countedFor == nil && !isAdded
                ? (calendarWorkspace.map { [$0] } ?? active).filter { workspace in
                    !workspace.isArchived && !timeOff.marks(of: workspace.id).contains {
                        $0.interval.start < meeting.end && meeting.start < $0.interval.end
                    }
                }
                : []
            if !countChoices.isEmpty {
                return MeetingOffer(
                    meeting: meeting, step: .count, workspace: calendarWorkspace, choices: countChoices,
                    countedFor: nil, isAdded: false,
                )
            }
            return MeetingOffer(
                meeting: meeting, step: isAdded || countedFor != nil ? .remove : nil, workspace: nil, choices: [],
                countedFor: countedFor, isAdded: isAdded,
            )
        }
    }

    /// The offer of `meeting`, or `nil` for a meeting that is not counted
    /// or not of the day.
    public func offer(for meeting: CalendarEvent) -> MeetingOffer? {
        offers.first { $0.meeting == meeting }
    }
}
