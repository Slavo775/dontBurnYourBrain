import DontBurnCore
import SwiftData
import SwiftUI

/// Today as a timeline, one row per hour from midnight to midnight, after the
/// prototype's day plan (`m-cal`): the meetings in grey, the day's entries
/// and the running block in their workspace colors, time off of part of the
/// day hatched, see ``OffHoursView``, and a line at now. It
/// opens scrolled to an hour before now. Edit, Split and Delete stay in the
/// list. A meeting that is over and not tracked says so, with "Add as
/// meeting", which asks for a workspace when its calendar has none.
///
/// VoiceOver reads the items alone, in time order.
struct TodayTimeline: View {
    let timeline: DayTimeline
    let now: Date
    /// The workspaces "Add as meeting" offers for a calendar with none.
    let workspaces: [Workspace]
    /// Takes a meeting as meeting entries in the workspace with that identifier.
    let addMeeting: (CalendarEvent, UUID) -> Void

    private static let hourHeight: CGFloat = 44
    /// The hours' column, left of the first line: a 38 pt label and its gap.
    private static let gutter: CGFloat = 46
    /// The room between an item and the lines' ends.
    private static let itemInset: CGFloat = 8
    /// The room above the first line and below the last, for their labels.
    private static let edgeRoom: CGFloat = 16
    /// The least time a meeting that offers "Add as meeting" is drawn over,
    /// so its line and its button show however short it is, as Calendar
    /// draws a short event: the height of a half-hour item.
    private static let offerSpan: TimeInterval = 30 * 60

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
                    items(width: area.size.width - Self.gutter)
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

    /// Each item in its lane, right of the hours' gutter, and the line at now
    /// over them. Items that overlap share the width, and the others take all
    /// of it. Time off of part of the day takes a lane as an item does. `width`
    /// runs from the first line to the right edge.
    private func items(width: CGFloat) -> some View {
        let items = timeline.items
        let ends = items.map(drawnEnd)
        let places = Self.places(
            ofUnsorted: zip(items, ends).map { ($0.start, $1) } + timeline.offHours.map { ($0.start, $0.end) },
        )
        return ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let slot = slot(from: item.start, to: ends[index], in: places[index], width: width)
                let elapsed = elapsed(of: item)
                TimelineItemView(
                    item: item, status: status(of: item), elapsed: elapsed, height: slot.height, adding: adding(item),
                )
                .frame(width: slot.width, height: slot.height)
                .offset(x: slot.minX, y: slot.minY)
                // A running item whose text has no room on either side of now covers the line,
                // so the line never crosses its text. The edge of its part that is over shows now.
                .zIndex(TimelineItemView.coversNow(height: slot.height, elapsed: elapsed) ? 2 : 0)
                // In time order, whatever their places.
                .accessibilitySortPriority(places[index].priority)
            }
            ForEach(Array(timeline.offHours.enumerated()), id: \.element.id) { index, off in
                let place = places[items.count + index]
                let slot = slot(from: off.start, to: off.end, in: place, width: width)
                OffHoursView(off: off, day: timeline.bounds, height: slot.height)
                    .frame(width: slot.width, height: slot.height)
                    .offset(x: slot.minX, y: slot.minY)
                    .accessibilitySortPriority(place.priority)
            }
            nowLine(width: width)
                .zIndex(1)
        }
        .accessibilityElement(children: .contain)
    }

    /// Where a span from `start` to `end` is drawn in `place`, 1 pt off each
    /// end, so items that touch stay apart.
    private func slot(from start: Date, to end: Date, in place: Place, width: CGFloat) -> CGRect {
        let laneWidth = (width - 2 * Self.itemInset) / CGFloat(place.lanes)
        let top = y(start)
        return CGRect(
            x: Self.gutter + Self.itemInset + CGFloat(place.lane) * laneWidth, y: top + 1,
            width: max(laneWidth - (place.lanes > 1 ? 4 : 0), 0), height: max(y(end) - top - 2, 3),
        )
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

    /// What stands at the item's end: the running block's state and time
    /// left, an entry's kind, or "not tracked" for a meeting that can be
    /// added. Another meeting says what it is in its second part instead.
    private func status(of item: DayTimeline.Item) -> Text? {
        switch item.kind {
        case .meeting:
            item.isNotTracked ? Text("not tracked") : nil
        case let .entry(entry):
            Text(entry.entry.kind.name)
        case .runningBlock:
            item.blockStatus
        }
    }

    /// "Add as meeting" for a meeting that is not tracked, or `nil`.
    private func adding(_ item: DayTimeline.Item) -> AddMeeting? {
        guard item.isNotTracked, case let .meeting(meeting) = item.kind else { return nil }
        return AddMeeting(workspace: item.workspace, workspaces: workspaces) { addMeeting(meeting, $0) }
    }

    /// Where the item is drawn to: its end, or for a meeting that offers "Add
    /// as meeting", at least ``offerSpan`` after its start, within the day.
    private func drawnEnd(of item: DayTimeline.Item) -> Date {
        guard item.isNotTracked else { return item.end }
        return max(item.end, min(item.start.addingTimeInterval(Self.offerSpan), timeline.bounds.end))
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

    /// A span's lane, how many lanes its group has, and its priority for
    /// VoiceOver, which reads the spans in time order.
    private struct Place {
        let lane: Int
        let lanes: Int
        let priority: Double
    }

    /// The ``Place`` of each of `spans`, in any order, after ``places(of:)``.
    /// Spans that start together keep their order.
    private static func places(ofUnsorted spans: [(start: Date, end: Date)]) -> [Place] {
        let order = spans.indices.sorted { (spans[$0].start, $0) < (spans[$1].start, $1) }
        var result = Array(repeating: Place(lane: 0, lanes: 1, priority: 0), count: spans.count)
        for (rank, (index, place)) in zip(order, places(of: order.map { spans[$0] })).enumerated() {
            result[index] = Place(lane: place.lane, lanes: place.lanes, priority: Double(spans.count - rank))
        }
        return result
    }

    /// The lane of each of `items`, the spans as drawn in the order of their
    /// starts, and how many lanes its group has. A group is a run of items
    /// that overlap one another, directly or through others. Each item takes
    /// the first lane free at its start.
    private static func places(of items: [(start: Date, end: Date)]) -> [(lane: Int, lanes: Int)] {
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
/// for it shows the bar and the tint alone. A meeting that offers "Add as
/// meeting" is never drawn that short, so its button always shows.
private struct TimelineItemView: View {
    let item: DayTimeline.Item
    let status: Text?
    /// The running block's part above now, drawn stronger.
    let elapsed: CGFloat
    let height: CGFloat
    /// "Add as meeting" at its end, or `nil`.
    let adding: AddMeeting?

    /// The height of the line of text, at 12.5 pt.
    private static let lineHeight: CGFloat = 15
    /// The least room between the text and the line at now, or the item's edge.
    private static let margin: CGFloat = 3

    /// Where the running item's text starts, so the line at now never
    /// crosses it: below the part that is over, as the prototype puts it, or
    /// above that part when there is no room below, centred in it. `nil` when
    /// neither part has room, and for an item with no part over.
    static func runningTextTop(height: CGFloat, elapsed: CGFloat) -> CGFloat? {
        guard elapsed > 0 else { return nil }
        let below = height - elapsed - 1
        let above = elapsed - 1
        if below >= lineHeight + 2 * margin {
            return elapsed + 1 + min(9, (below - lineHeight) / 2)
        }
        if above >= lineHeight + 2 * margin {
            return min(8, (above - lineHeight) / 2)
        }
        return nil
    }

    /// Whether a running item shows its text but has no room for it on
    /// either side of now, so it is drawn over the line at now.
    static func coversNow(height: CGFloat, elapsed: CGFloat) -> Bool {
        elapsed > 0 && height >= 14 && runningTextTop(height: height, elapsed: elapsed) == nil
    }

    var body: some View {
        let runningTop = Self.runningTextTop(height: height, elapsed: elapsed)
        // Meetings centre their line in the prototype, whatever their length. A running item
        // centres it only when it has no room on either side of now, and then covers the line.
        let isCentred = elapsed > 0 ? runningTop == nil : height < 32 || item.isMeeting
        let corner = min(8, height / 2)
        ZStack(alignment: isCentred ? .leading : .topLeading) {
            // The tint is the item's own view, so one too short for its line still shows.
            Color.surface
            if item.isCounted {
                item.barColor.opacity(0.14)
            } else {
                // A meeting of a workspace that is off, hatched as the prototype's `b.off`. Its words say so too.
                Hatching(color: item.barColor)
            }
            item.barColor.opacity(0.2)
                .frame(height: elapsed)
                .frame(maxHeight: .infinity, alignment: .top)
            if height >= 14 {
                // In a narrow lane the detail gives way first, then the status, and the title last.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: item.title)
                        .fontWeight(item.isCounted ? .semibold : .medium)
                        .foregroundStyle(item.isCounted ? Color.ink : Color.muted)
                        .layoutPriority(2)
                    if item.isMeeting {
                        // A meeting's source is a short label, so it shows whole or not at all. One
                        // that is not counted keeps "not counted", so the hatching never speaks alone.
                        ViewThatFits(in: .horizontal) {
                            item.timelineDetail?
                                .foregroundStyle(Color.muted)
                            if !item.isCounted {
                                Text("not counted")
                                    .foregroundStyle(Color.muted)
                            }
                            Color.clear.frame(width: 0, height: 0)
                        }
                    } else {
                        item.timelineDetail?
                            .foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                    if let adding {
                        // "not tracked" goes whole before the title is cut, then the button
                        // shortens to "Add", and it never goes.
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                status?
                                    .foregroundStyle(Color.muted)
                                adding
                            }
                            adding
                            adding.compact
                        }
                        .layoutPriority(1)
                    } else {
                        status?
                            .foregroundStyle(Color.muted)
                            .layoutPriority(1)
                    }
                }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, runningTop ?? (isCentred ? 0 : max(8, min(10, height - 24))))
            }
        }
        .overlay(alignment: .leading) {
            item.barColor.frame(width: 4)
        }
        .clipShape(.rect(cornerRadius: corner))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.isNotTracked ? Text("\(item.spokenLabel), not tracked") : item.spokenLabel)
        .accessibilityActions {
            if let adding {
                adding.actions
            }
        }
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
    return timeline.map {
        TodayTimeline(timeline: $0, now: now, workspaces: [], addMeeting: { _, _ in }).frame(width: 650, height: 500)
    }
}

#Preview {
    timelinePreview()
}
