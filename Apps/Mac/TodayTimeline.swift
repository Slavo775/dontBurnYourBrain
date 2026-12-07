import DontBurnCore
import SwiftData
import SwiftUI

/// Today as a timeline, one row per hour from midnight to midnight, after the
/// prototype's day plan (`m-cal`): the meetings in grey, the day's entries
/// and the running block in their workspace colors, and a line at now. It
/// opens scrolled to an hour before now. It only shows: Add, Edit, Split and
/// Delete stay in the list.
///
/// VoiceOver reads the items alone, in time order.
struct TodayTimeline: View {
    let timeline: DayTimeline
    let now: Date

    private static let hourHeight: CGFloat = 44
    /// The hours' column, left of the first line: a 38 pt label and its gap.
    private static let gutter: CGFloat = 46
    /// The room between an item and the lines' ends.
    private static let itemInset: CGFloat = 8
    /// The room above the first line and below the last, for their labels.
    private static let edgeRoom: CGFloat = 16

    @State private var position = ScrollPosition()

    var body: some View {
        let hours = hourMarks
        ScrollView {
            VStack(spacing: 0) {
                ForEach(hours.indices, id: \.self) { index in
                    HourRow(label: timeOfDay(hours[index]), height: Self.hourHeight, gutter: Self.gutter)
                }
                // The day's end.
                Color.line.frame(height: 1).padding(.leading, Self.gutter)
            }
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) {
                GeometryReader { area in
                    let width = area.size.width - Self.gutter
                    items(width: width - 2 * Self.itemInset)
                        .offset(x: Self.gutter + Self.itemInset)
                    nowLine(width: width)
                }
            }
            .padding(.vertical, Self.edgeRoom)
            .padding(.leading, 20)
            .padding(.trailing, 28)
        }
        .scrollPosition($position)
        // The window's title bar is see-through, so the hours that scroll up
        // would stand behind the title. They stop at its edge instead.
        .clipped()
        .onAppear {
            // The line an hour before now at the top, with its label whole above it, so what comes next is in view.
            let hour = max(Int(now.timeIntervalSince(timeline.bounds.start) / 3600) - 1, 0)
            position.scrollTo(y: Self.edgeRoom + CGFloat(hour) * Self.hourHeight - 12)
        }
    }

    /// Each item in its lane. Items that overlap share the width, and the
    /// others take all of it.
    private func items(width: CGFloat) -> some View {
        let places = Self.places(of: timeline.items)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(timeline.items.enumerated()), id: \.element.id) { index, item in
                let top = y(item.start)
                // 1 pt off each end, so items that touch stay apart.
                let height = max(y(item.end) - top - 2, 3)
                let place = places[index]
                let laneWidth = width / CGFloat(place.lanes)
                TimelineItemView(item: item, status: status(of: item), elapsed: elapsed(of: item), height: height)
                    .frame(width: max(laneWidth - (place.lanes > 1 ? 4 : 0), 0), height: height)
                    .offset(x: CGFloat(place.lane) * laneWidth, y: top + 1)
                    // In time order, whatever their places.
                    .accessibilitySortPriority(Double(timeline.items.count - index))
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The prototype's line at now: 2 pt in the `bad` color, from just left
    /// of the first line, with a dot at its start.
    @ViewBuilder
    private func nowLine(width: CGFloat) -> some View {
        if timeline.bounds.contains(now) {
            Color.bad
                .frame(width: width + 6, height: 2)
                .overlay(alignment: .leading) {
                    Circle().fill(Color.bad).frame(width: 8, height: 8).offset(x: -4)
                }
                .offset(x: Self.gutter - 6, y: y(now) - 1)
                .accessibilityHidden(true)
        }
    }

    /// What stands at the item's end: the running block's time left, or an
    /// entry's kind. A meeting says it in its second part instead.
    private func status(of item: DayTimeline.Item) -> Text? {
        switch item.kind {
        case .meeting:
            return nil
        case let .entry(entry):
            return Text(entry.entry.kind.name)
        case .runningBlock:
            // Cut at midnight, the block's own end is past the day, so it gives no time left.
            guard item.end < timeline.bounds.end else { return Text("running") }
            return Text("running, \(MenuBarLabel.hoursAndMinutes(max(item.end.timeIntervalSince(now), 0))) left")
        }
    }

    /// How far the running block reaches above now, which the prototype
    /// draws stronger. Zero for the others.
    private func elapsed(of item: DayTimeline.Item) -> CGFloat {
        guard case .runningBlock = item.kind else { return 0 }
        return max(y(min(now, item.end)) - y(item.start) - 1, 0)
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

    /// The lane of each of `items`, in order, and how many lanes its group
    /// has. A group is a run of items that overlap one another, directly or
    /// through others. Each item takes the first lane free at its start.
    private static func places(of items: [DayTimeline.Item]) -> [(lane: Int, lanes: Int)] {
        var places: [(lane: Int, lanes: Int)] = []
        var ends: [Date] = []
        var groupStart = 0
        var groupEnd = Date.distantPast
        func closeGroup(before index: Int) {
            for member in groupStart ..< index {
                places[member].lanes = ends.count
            }
            ends = []
            groupStart = index
        }
        for (index, item) in items.enumerated() {
            if item.start >= groupEnd {
                closeGroup(before: index)
            }
            if let free = ends.firstIndex(where: { $0 <= item.start }) {
                places.append((free, 1))
                ends[free] = item.end
            } else {
                places.append((ends.count, 1))
                ends.append(item.end)
            }
            groupEnd = max(groupEnd, item.end)
        }
        closeGroup(before: items.count)
        return places
    }
}

/// One hour: its line, and its label in the gutter, centred on the line.
private struct HourRow: View {
    let label: String
    let height: CGFloat
    let gutter: CGFloat

    var body: some View {
        Color.line
            .frame(height: 1)
            .padding(.leading, gutter)
            .overlay(alignment: .leading) {
                // A frame with no height centres the label on the line.
                Text(verbatim: label)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .fixedSize()
                    .frame(width: gutter - 8, height: 0, alignment: .trailing)
            }
            .frame(height: height, alignment: .top)
    }
}

/// One item on the timeline, as the prototype's `b`: a 4 pt bar in its
/// color on a pale tint of it, and one line with the title, what it is, and
/// its status at the end. A short item centres the line, and one too short
/// for it shows the bar and the tint alone.
private struct TimelineItemView: View {
    let item: DayTimeline.Item
    let status: Text?
    /// The running block's part above now, drawn stronger.
    let elapsed: CGFloat
    let height: CGFloat

    var body: some View {
        // Meetings centre their line in the prototype, whatever their length.
        let isCentred = height < 32 || item.isMeeting
        let corner = min(8, height / 2)
        ZStack(alignment: isCentred ? .leading : .topLeading) {
            // The tint is the item's own view, so one too short for its line still shows.
            Color.surface
            item.barColor.opacity(0.14)
            item.barColor.opacity(0.2)
                .frame(height: elapsed)
                .frame(maxHeight: .infinity, alignment: .top)
            if height >= 14 {
                // In a narrow lane the detail gives way first, then the status, and the title last.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: item.title)
                        .fontWeight(.semibold)
                        .layoutPriority(2)
                    item.timelineDetail?
                        .foregroundStyle(Color.muted)
                    Spacer(minLength: 0)
                    status?
                        .foregroundStyle(Color.muted)
                        .layoutPriority(1)
                }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                // Below the part that is over, as the prototype puts it, while there is room.
                .padding(.top, isCentred ? 0 : max(8, min(elapsed + 10, height - 24)))
            }
        }
        .overlay(alignment: .leading) {
            item.barColor.frame(width: 4)
        }
        .clipShape(.rect(cornerRadius: corner))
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
