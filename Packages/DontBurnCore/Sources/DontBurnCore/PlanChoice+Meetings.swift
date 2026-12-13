import Foundation

// The meetings among the timeline's items: what they offer the keys, see
// ``PlanChoice``. Which meeting offers what is ``MeetingOffers``'s rule.

extension PlanChoice {
    /// The offer of the meeting of `day` that `item` names, or `nil` for
    /// anything else or a meeting that offers nothing now.
    public static func meeting(_ item: Item?, in day: PlanningDay) -> MeetingOffer? {
        guard case let .meeting(key) = item else { return nil }
        return day.meetingOffers.offers.first { $0.meeting.key == key && offersSomething($0) }
    }

    /// The meeting of `day` he is not going to that `item` names, or `nil`
    /// for anything else.
    public static func skipped(_ item: Item?, in day: PlanningDay) -> CalendarEvent? {
        guard case let .meeting(key) = item else { return nil }
        return day.timeOff.day.skipped.first { $0.key == key }
    }

    /// Whether `offer` gives the keys something to take: a step, or a mark.
    static func offersSomething(_ offer: MeetingOffer) -> Bool {
        offer.step != nil || !offer.attendances.isEmpty
    }

    /// What `intent` does with the chosen `meeting`: Return adds or counts
    /// it, Delete asks to remove it from tracked time once that takes
    /// something back, or else marks it "Not going", ⇧Delete marks a
    /// repeating one "Not going to any", and the keys that move or stretch
    /// do nothing. `nil` for the arrow keys and Escape, which act as on any item.
    static func outcome(of intent: Intent, on meeting: MeetingOffer) -> Outcome? {
        switch intent {
        case .open: meeting.stepOnReturn.map { .meeting($0, meeting) } ?? .ignored
        case .remove:
            meeting.stepOnDelete.map { .meeting($0, meeting) }
                ?? meeting.attendanceOnDelete.map { .attendance($0, meeting.meeting) } ?? .ignored
        case .removeSeries: meeting.attendanceOnShiftDelete.map { .attendance($0, meeting.meeting) } ?? .ignored
        case .moveEarlier, .moveLater, .shorter, .longer, .insert: .ignored
        case .previous, .next, .dismiss: nil
        }
    }

    /// What `intent` does with the chosen meeting `skipped`, which he is not
    /// going to: Return takes it back, "Going after all", and the other keys
    /// that act on an item do nothing. `nil` for the arrow keys and Escape.
    static func outcome(of intent: Intent, onSkipped skipped: CalendarEvent) -> Outcome? {
        switch intent {
        case .open: .attendance(.goingAfterAll, skipped)
        case .remove, .removeSeries, .moveEarlier, .moveLater, .shorter, .longer, .insert: .ignored
        case .previous, .next, .dismiss: nil
        }
    }
}
