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
    /// One he is not going to lies there too, behind the free time.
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

/// A meeting he is not going to, behind the free time and the plan, as a
/// past day's plan lies behind what was tracked, so its time takes a click
/// or a drag like any free time, and a block drawn over it lies on top. It
/// is a meeting's grey bar and tint, faded, and its words stand in the strip
/// the items over it leave at its right: the title, then "not going", on
/// one line when it is short. The words are not faded, so they say what it
/// is and stay readable. Its menu, VoiceOver's press and Return take it
/// back, "Going after all". The source and the times are in its tooltip.
struct SkippedMeetingItem: View {
    let item: DayTimeline.Item
    let height: CGFloat
    /// How many strips stand right of its own, for the words of what overlaps it behind.
    let stripsAfter: Int
    /// "Going after all", or `nil` without the window's ``MeetingActions``.
    let attendance: MeetingAttendance?
    /// Whether the timeline's keys chose it, with the focus there or not, which VoiceOver says.
    let isSelected: Bool

    var body: some View {
        // As a past day's planned block: two lines from 40 pt, one under 30 pt, centred under 40 pt.
        let isShort = height < 30
        let isCentred = height < 40
        ZStack {
            Color.surface
            item.barColor.opacity(0.14)
        }
        .overlay(alignment: .leading) {
            item.barColor.frame(width: 4)
        }
        .clipShape(.rect(cornerRadius: min(8, height / 2)))
        // Its time is free, so it stands back.
        .opacity(0.45)
        .overlay(alignment: isCentred ? .trailing : .topTrailing) {
            if height >= 8 {
                Group {
                    if isShort {
                        // "not going" stays whole, and the title is cut first.
                        HStack(spacing: 4) {
                            title
                            notGoing.fixedSize()
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            title
                            notGoing
                        }
                    }
                }
                .font(.system(size: height < 14 ? 9 : 11))
                .lineLimit(1)
                .padding(.leading, 10)
                .padding(.trailing, 8)
                .padding(.top, isCentred ? 0 : 6)
                .frame(width: TodayTimeline.pastStrip, alignment: .leading)
                .padding(.trailing, CGFloat(stripsAfter) * TodayTimeline.pastStrip)
            }
        }
        .help(item.spokenStatusLabel)
        .accessibilityElement(children: .ignore)
        // Return and VoiceOver's press take it back, so it reads as a button, and reports that the keys chose it.
        .accessibilityAddTraits(attendance?.press == nil ? [] : .isButton)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(item.spokenStatusLabel)
        .accessibilityActions {
            if let attendance {
                attendance.actions
            }
        }
        .modifier(MeetingPress(press: attendance?.press))
    }

    /// The title, muted as a meeting that does not count, since it stands back.
    private var title: some View {
        Text(verbatim: item.title)
            .fontWeight(.medium)
            .foregroundStyle(Color.muted)
    }

    private var notGoing: some View {
        Text("not going")
            .foregroundStyle(Color.muted)
    }
}
