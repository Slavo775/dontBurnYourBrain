import DontBurnCore
import SwiftData
import SwiftUI

/// Today as a timeline, one row per hour from midnight to midnight, after the
/// prototype's day plan (`m-cal`): the meetings in grey, the day's entries
/// and the running block in their workspace colors, time off of part of the
/// day hatched, see ``OffHoursView``, and a line at now. It
/// opens scrolled to an hour before now. Edit, Split and Delete stay in the
/// list. A meeting that is over and not tracked says so, with "Add as
/// meeting", one that has not started offers "Count for Acme", each asking
/// for a workspace when its calendar has none, and one that was added or
/// counted offers "Remove from tracked time", see ``MeetingOffers``. One
/// neither added nor counted offers "Not going" in its menu, and a meeting
/// he is not going to lies faded behind the free time and the plan, with
/// "Going after all", see ``SkippedMeetingItem``. The window's
/// ``MeetingActions`` take them, on every day.
///
/// VoiceOver reads the items alone, in time order. With a plan, the day's
/// planned blocks and breaks and its free time show too, see ``TimelinePlan``. A past
/// day shows its plan read-only, behind what was tracked, see ``past``.
struct TodayTimeline: View {
    let timeline: DayTimeline
    let now: Date
    /// The day's plan, or `nil` for none.
    var plan: TimelinePlan?
    /// A past day's plan, which Today draws behind what was tracked and
    /// never changes, or `nil`. Its meetings still offer their steps.
    var past: PastPlan?

    @Environment(\.meetingActions) var meetingActions
    /// The shown day's review, which offers an added meeting's "Log to KEY…".
    @Environment(\.dayReview) private var dayReview

    static let hourHeight: CGFloat = 44
    /// The hours' column, left of the first line: a 38 pt label and its gap.
    private static let gutter: CGFloat = 46
    /// The room between an item and the lines' ends.
    private static let itemInset: CGFloat = 8
    /// The room above the first line and below the last, for their labels.
    private static let edgeRoom: CGFloat = 16
    /// The least time a meeting with a button is drawn over, so its line
    /// and its button show however short it is, as Calendar draws a short
    /// event: the height of a half-hour item.
    static let offerSpan: TimeInterval = 30 * 60

    @State private var position = ScrollPosition()
    /// What shows of the day, in its own coordinates, so a chosen item is scrolled into view.
    @State private var visible = CGRect.zero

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
        .onScrollGeometryChange(for: CGRect.self, of: \.visibleRect) { visible = $1 }
        .onChange(of: plan?.choice.item) { _, item in reveal(item) }
        .onChange(of: plan?.choice.selection) { reveal(plan?.choice.item) }
        // The window's title bar is see-through, so the hours that scroll up
        // would stand behind the title. They stop at its edge instead.
        .clipped()
        .onAppear(perform: scrollToStart)
        // Each day opens scrolled to its own morning.
        .onChange(of: timeline.bounds.start, scrollToStart)
    }

    /// Scrolls the line an hour before now to the top, with its label whole
    /// above it, so what comes next is in view. On another day, an hour
    /// before its working day.
    private func scrollToStart() {
        let workingDay = plan?.workingDay ?? past?.workingDay
        let from = timeline.bounds.contains(now) ? now : workingDay?.start ?? timeline.bounds.start
        let hour = max(Int(from.timeIntervalSince(timeline.bounds.start) / 3600) - 1, 0)
        position.scrollTo(y: Self.edgeRoom + CGFloat(hour) * Self.hourHeight - 12)
    }

    /// Scrolls the plan's `item` into view, with room above it, unless it shows already.
    private func reveal(_ item: PlanChoice.Item?) {
        guard let item, let span = plan?.span(of: item, in: timeline.bounds) ?? meetingSpan(of: item) else { return }
        let top = Self.edgeRoom + y(span.start)
        guard top < visible.minY || Self.edgeRoom + y(span.end) > visible.maxY else { return }
        position.scrollTo(y: max(top - Self.hourHeight / 2, 0))
    }

    /// Each item in its lane, right of the hours' gutter, and the line at now
    /// over them. Items that overlap share the width, and the others take all
    /// of it. Time off of part of the day takes a lane as an item does. `width`
    /// runs from the first line to the right edge. A past day's plan and the
    /// meetings he is not going to lie behind them, see ``behindLayer(_:priorities:width:)``,
    /// and those that meet one leave ``pastStrip`` free at their right for its
    /// words, one strip for each that overlaps another there.
    private func items(width: CGFloat) -> some View {
        // A meeting he is not going to lies behind: its time is free to click and draw on.
        let items = timeline.items.filter { !$0.isSkipped }
        let skipped = timeline.items.filter(\.isSkipped)
        let ends = items.map(drawnEnd)
        let spans = zip(items, ends).map { ($0.start, $1) } + timeline.offHours.map { ($0.start, $0.end) }
        let front = spans + (plan?.spans(in: timeline.bounds) ?? [])
        let behind = behindSpans(skipped)
        // VoiceOver reads what lies behind among the items, in time order too.
        let order = Self.places(ofUnsorted: front + behind)
        let places = zip(Self.places(ofUnsorted: front), order).map {
            Place(lane: $0.lane, lanes: $0.lanes, priority: $1.priority)
        }
        let strips = Self.strips(front, behind: behind)
        let widths = strips.map { max(width - CGFloat($0) * Self.pastStrip, 0) }
        return ZStack(alignment: .topLeading) {
            behindLayer(skipped, priorities: order.dropFirst(front.count).map(\.priority), width: width)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let slot = slot(from: item.start, to: ends[index], in: places[index], width: widths[index])
                let elapsed = elapsed(of: item)
                let adding = adding(item)
                let attendance = attendance(item)
                let isChosen = isChosen(item)
                TimelineItemView(
                    item: item, status: status(of: item), elapsed: elapsed, height: slot.height, adding: adding,
                    attendance: attendance, isSelected: isSelected(item),
                )
                .overlay { FocusOutline(isFocused: isChosen, height: slot.height) }
                .meetingMenu(adding, attendance, MeetingLogs(item, review: dayReview))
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
                let slot = slot(from: off.start, to: off.end, in: place, width: widths[items.count + index])
                OffHoursView(off: off, day: timeline.bounds, height: slot.height)
                    .frame(width: slot.width, height: slot.height)
                    .offset(x: slot.minX, y: slot.minY)
                    .accessibilitySortPriority(place.priority)
            }
            if let plan {
                planLayer(plan, places: places.dropFirst(spans.count), widths: widths.dropFirst(spans.count))
            }
            nowLine(width: width)
                .zIndex(1)
        }
        .accessibilityElement(children: .contain)
    }

    /// Where a span from `start` to `end` is drawn in `place`, 1 pt off each
    /// end, so items that touch stay apart.
    func slot(from start: Date, to end: Date, in place: Place, width: CGFloat) -> CGRect {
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

#if DEBUG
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
        TodayTimeline(timeline: $0, now: now).frame(width: 650, height: 500)
    }
}

#Preview {
    timelinePreview()
}
#endif
