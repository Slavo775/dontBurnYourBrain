import DontBurnCore
import SwiftUI

// The meetings on Today's timeline: each one's button, how far it is drawn,
// and whether the timeline's keys chose it. See ``MeetingOffers``.

extension TodayTimeline {
    /// The button of a meeting that offers a step, see ``MeetingOffer``, or
    /// `nil`, as without the window's ``MeetingActions``.
    func adding(_ item: DayTimeline.Item) -> AddMeeting? {
        guard let meetingActions, let offer = item.offer else { return nil }
        return AddMeeting(offer, actions: meetingActions)
    }

    /// The marks of a meeting, see ``MeetingAttendance``, or `nil`, as
    /// without the window's ``MeetingActions``.
    func attendance(_ item: DayTimeline.Item) -> MeetingAttendance? {
        MeetingAttendance(item, actions: meetingActions)
    }

    /// Where the item is drawn to: its end, or for a meeting with a button,
    /// at least ``offerSpan`` after its start, within the day.
    func drawnEnd(of item: DayTimeline.Item) -> Date {
        guard adding(item) != nil else { return item.end }
        return max(item.end, min(item.start.addingTimeInterval(Self.offerSpan), timeline.bounds.end))
    }

    /// Whether `item` is a meeting the timeline's keys have chosen.
    func isChosen(_ item: DayTimeline.Item) -> Bool {
        guard case let .meeting(meeting) = item.kind else { return false }
        return plan?.isChosen(.meeting(meeting.key)) == true
    }

    /// Whether the keys chose `item`, focused or not, which VoiceOver says, as on a planned block.
    func isSelected(_ item: DayTimeline.Item) -> Bool {
        guard case let .meeting(meeting) = item.kind else { return false }
        return plan?.choice.item == .meeting(meeting.key)
    }

    /// Where the meeting `item` names lies on the day, or `nil` for another item.
    func meetingSpan(of item: PlanChoice.Item) -> (start: Date, end: Date)? {
        guard case let .meeting(key) = item else { return nil }
        return timeline.items.first { item in
            if case let .meeting(meeting) = item.kind {
                meeting.key == key
            } else {
                false
            }
        }.map { ($0.start, drawnEnd(of: $0)) }
    }
}
