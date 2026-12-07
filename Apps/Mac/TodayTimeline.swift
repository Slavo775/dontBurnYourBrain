import DontBurnCore
import SwiftData
import SwiftUI

/// Today as a timeline, one row per hour from midnight to midnight: the
/// meetings in grey, the day's entries and the running block in their
/// workspace colors. It opens scrolled to just before now. It only shows:
/// Add, Edit, Split and Delete stay in the list.
///
/// VoiceOver reads the items alone, in time order.
struct TodayTimeline: View {
    let timeline: DayTimeline
    let now: Date

    private static let hourHeight: CGFloat = 44
    private static let labelWidth: CGFloat = 56

    var body: some View {
        let hours = hourMarks
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(hours.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 8) {
                            Text(timeOfDay(hours[index]))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Color.muted)
                                .frame(width: Self.labelWidth - 8, alignment: .trailing)
                                .offset(y: -6)
                            Color.line.frame(height: 1)
                        }
                        .frame(height: Self.hourHeight, alignment: .top)
                        .id(index)
                    }
                }
                .accessibilityHidden(true)
                .overlay(alignment: .topLeading) {
                    GeometryReader { area in
                        items(width: area.size.width - Self.labelWidth)
                            .offset(x: Self.labelWidth)
                    }
                }
                .padding(.vertical, 12)
                .padding(.trailing, 20)
            }
            .onAppear {
                // An hour before now, so what comes next is in view.
                let hour = Int(now.timeIntervalSince(timeline.bounds.start) / 3600) - 1
                scroller.scrollTo(min(max(hour, 0), max(hours.count - 1, 0)), anchor: .top)
            }
        }
    }

    /// Each item in its lane, and the line at now.
    private func items(width: CGFloat) -> some View {
        let lanes = Self.lanes(of: timeline.items)
        let laneWidth = width / CGFloat(max(lanes.count, 1))
        return ZStack(alignment: .topLeading) {
            ForEach(Array(timeline.items.enumerated()), id: \.element.id) { index, item in
                let top = y(item.start)
                TimelineItemView(item: item)
                    .frame(width: max(laneWidth - 4, 0), height: max(y(item.end) - top, 18))
                    .offset(x: CGFloat(lanes.lane[index]) * laneWidth, y: top)
                    // In time order, whatever their places.
                    .accessibilitySortPriority(Double(timeline.items.count - index))
            }
            if timeline.bounds.contains(now) {
                Color.red
                    .frame(width: width, height: 1)
                    .offset(y: y(now))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Where `date` lies below midnight.
    private func y(_ date: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(timeline.bounds.start) / 3600) * Self.hourHeight
    }

    /// The hours of the day, an hour apart from midnight on, so a day when
    /// the clocks change has 23 or 25 of them.
    private var hourMarks: [Date] {
        let count = Int((timeline.bounds.duration / 3600).rounded(.up))
        return (0 ..< count).map { timeline.bounds.start.addingTimeInterval(TimeInterval($0) * 3600) }
    }

    /// The lane of each of `items`, in order: the first lane free at its
    /// start, so items that overlap sit side by side. `count` is how many.
    private static func lanes(of items: [DayTimeline.Item]) -> (lane: [Int], count: Int) {
        var ends: [Date] = []
        var lane: [Int] = []
        for item in items {
            if let free = ends.firstIndex(where: { $0 <= item.start }) {
                lane.append(free)
                ends[free] = item.end
            } else {
                lane.append(ends.count)
                ends.append(item.end)
            }
        }
        return (lane, ends.count)
    }
}

/// One item on the timeline: its title, and what it is.
private struct TimelineItemView: View {
    let item: DayTimeline.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item.title)
                .fontWeight(.semibold)
            HStack(spacing: 4) {
                Text(verbatim: timeRange(item.start, item.end))
                    .monospacedDigit()
                item.detail
            }
            .font(.caption)
            .foregroundStyle(Color.muted)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(item.barColor.opacity(0.18), in: .rect(cornerRadius: 6))
        .overlay(alignment: .leading) {
            item.barColor.frame(width: 3)
        }
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
    }
}

@MainActor
private func timelinePreview() -> some View {
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    let container = ModelContainer.sample
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(now, in: .current, events: SampleData.meetings(on: now, in: .current), choices: counted)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    let timeline = container.flatMap { container in
        try? DayTimeline(
            day: now, entries: DayLog(day: now, in: container.mainContext, now: now, calendar: .current).items,
            meetings: meetings, choices: counted, in: container.mainContext, now: now, calendar: .current,
        )
    }
    return timeline.map { TodayTimeline(timeline: $0, now: now).frame(width: 650, height: 500) }
}

#Preview {
    timelinePreview()
}
