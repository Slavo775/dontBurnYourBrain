import DontBurnCore
import os
import SwiftData
import SwiftUI

// A past day in Today compares its plan with what happened: Today's
// timeline, read-only, with each planned block an outline at its planned
// time behind what was tracked, and the numbers beside it. Nothing here
// changes the plan.

/// A past day in ``DayView``: its plan against what happened.
@MainActor
struct PastDay {
    let context: ModelContext
    /// The days read for it, with their meetings and Out of office entries, see ``TimeOffReader``.
    let meetings: [MeetingDay]
    let workingHours: WorkingHours

    /// The day whose entries `log` reads, at `now`, as far as it can be
    /// read, see ``DayRead``: its timeline and its plan, which its read-only
    /// timeline draws behind what was tracked and its list shows among the
    /// rows, or its entries alone.
    func read(_ log: () -> DayLog?, at now: Date) -> DayRead<PastPlan> {
        DayRead(calendar: .current, log: log) { plan(of: $0, at: now) } timeline: { timeline(of: $0, at: now) }
    }

    /// Whether the plan of the day of `log` compares at `now`, so the day
    /// opens on its timeline.
    func compares(_ log: DayLog, at now: Date) -> Bool {
        plan(of: log, at: now)?.compares == true
    }

    /// The plan of the day of `log` at `now`, or `nil` once the reason it
    /// could not be read is logged.
    private func plan(of log: DayLog, at now: Date) -> PastPlan? {
        do {
            return try PastPlan(meetingDay(of: log), log: log, workingHours: workingHours, in: context, now: now)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
                .error("Could not read a past day's plan: \(error.localizedDescription)")
            return nil
        }
    }

    /// The timeline of the day of `log` at `now`, or `nil` once the reason
    /// it could not be read is logged.
    private func timeline(of log: DayLog, at now: Date) -> DayTimeline? {
        let day = meetingDay(of: log)
        do {
            return try DayTimeline(
                day: log.day, entries: log.items, meetings: day, choices: day.choices, in: context, now: now,
                calendar: .current, workingHours: workingHours,
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read a past day's timeline: \(error.localizedDescription)")
            return nil
        }
    }

    /// The day of `log` with its meetings as read, or none for a day not
    /// read yet, as without a calendar.
    private func meetingDay(of log: DayLog) -> MeetingDay {
        meetings.first { $0.bounds.start == log.day }
            ?? MeetingDay(log.day, in: .current, events: [], choices: CalendarChoices([]))
    }
}

/// A past day: its timeline with the plan behind what was tracked, and,
/// when the plan compares, its numbers beside it, or below it while the
/// window is narrow.
struct HistoryPlanView: View {
    let timeline: DayTimeline
    let past: PastPlan
    let now: Date

    @State private var isNarrow = false

    var body: some View {
        let layout = isNarrow
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            TodayTimeline(timeline: timeline, now: now, past: past)
                // A new timeline when the layout changes, so it scrolls to its working day again.
                // The narrow layout kept the wide one's offset, and showed the night.
                .id(isNarrow)
            // As Today's summary: beside the timeline, or below it under a hairline.
            if past.compares {
                rail
                    .padding(isNarrow ? EdgeInsets(top: 14, leading: 20, bottom: 16, trailing: 28)
                        : EdgeInsets(top: 10, leading: 16, bottom: 20, trailing: 28))
                    .frame(width: isNarrow ? nil : PlanSummaryRail.width + 16 + 28, alignment: .topLeading)
                    .frame(maxWidth: isNarrow ? .infinity : nil, alignment: .leading)
                    .overlay(alignment: .top) {
                        if isNarrow {
                            Color.line.frame(height: 1)
                        }
                    }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 620 } action: { isNarrow = $0 }
    }

    /// The headline over the numbers, as Today's "Planned 6:00 of 8:00".
    /// Below a narrow timeline it stands left of them while it fits on one
    /// line, as in Today, and above them otherwise.
    @ViewBuilder
    private var rail: some View {
        let headline = Text("Plan against what happened")
            .font(.system(size: 13, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
        let numbers = ComparisonRail(comparison: past.comparison, isCompact: isNarrow)
        if isNarrow {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    headline
                        .fixedSize()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    numbers
                        .frame(width: PlanSummaryRail.width)
                }
                VStack(alignment: .leading, spacing: 8) {
                    headline
                    numbers
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 18) {
                headline
                numbers
            }
        }
    }
}

/// The numbers of a plan against what happened: planned and done per
/// workspace, then the work that had no plan. A day's beside its timeline,
/// or a week's or a month's under its chart.
struct ComparisonRail: View {
    let comparison: PlanComparison
    var isCompact = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Text("done")
                    .frame(width: PlanSummaryRail.column, alignment: .trailing)
                Text("plan")
                    .frame(width: PlanSummaryRail.column, alignment: .trailing)
            }
            .font(.system(size: 12))
            .foregroundStyle(Color.muted)
            .frame(minHeight: 22)
            .accessibilityHidden(true)
            ForEach(comparison.workspaces) { time in
                PlanTimeRow(
                    name: time.workspace.name.shownName, color: time.workspace.color.color, done: time.done,
                    planned: time.planned, isCompact: isCompact,
                )
            }
            PlanTimeRow(
                name: String(localized: "Unplanned"), color: Color.muted, done: comparison.unplanned, planned: nil,
                isCompact: isCompact,
            )
        }
        .font(.system(size: 13))
        .monospacedDigit()
        .frame(maxWidth: PlanSummaryRail.width)
    }
}

/// A block of a past day's plan, read-only: a dashed outline in its
/// workspace's color, grey once missed, at its planned time behind what was
/// tracked. Its words stand in the strip the tracked items leave at its
/// right, as a planned block's in Today: the workspace's name, in ink or
/// grey once missed, then "planned" or "missed" and the length, on one line
/// when the block is short. The outline and the words, not the color, tell
/// it from done work, and the name says whose it was once it is grey.
struct PastPlannedItem: View {
    let block: PastPlan.Block
    let height: CGFloat
    /// How many strips stand right of its own, for the words of what overlaps it behind.
    var stripsAfter = 0

    var body: some View {
        let color = block.isMissed ? Color.muted : block.block.workspace?.color.color ?? Color.muted
        let isShort = height < 30
        // Two lines take 26 pt, so a block under 40 pt centres them inside its outline.
        let isCentred = height < 40
        RoundedRectangle(cornerRadius: min(8, height / 2))
            .strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            .overlay(alignment: isCentred ? .trailing : .topTrailing) {
                if height >= 8 {
                    Group {
                        if isShort {
                            // As in Today: the length goes first, then the name is cut, and the state stays.
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 4) { name; state(withLength: true) }
                                HStack(spacing: 4) { name; state(withLength: false) }
                                HStack(spacing: 4) { name; state(withLength: false).fixedSize() }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
                                name
                                ViewThatFits(in: .horizontal) {
                                    state(withLength: true)
                                    state(withLength: false)
                                }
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
            .help(spokenLabel)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
    }

    private var name: some View {
        Text(verbatim: block.block.workspace?.name.shownName ?? "")
            .fontWeight(.semibold)
            .foregroundStyle(block.isMissed ? Color.muted : Color.ink)
    }

    /// "planned" or "missed", with the planned length when `withLength`, such as "planned, 1 h 30".
    private func state(withLength: Bool) -> some View {
        let length = blockLength(Int(block.interval.duration / 60))
        let words = switch (block.isMissed, withLength) {
        case (true, true): Text("missed, \(length)")
        case (false, true): Text("planned, \(length)")
        case (true, false): Text("missed")
        case (false, false): Text("planned")
        }
        return words.foregroundStyle(Color.muted)
    }

    /// "Personal from 16:00 to 16:45, Side project, missed", also its tooltip,
    /// since the strip has no room for the project or the issue.
    private var spokenLabel: Text {
        plannedSpokenLabel(block.block, from: block.interval.start, to: block.interval.end, isMissed: block.isMissed)
    }
}

extension TodayTimeline {
    /// The room the tracked items that meet a past day's plan leave at their
    /// right for the words of the plan behind them, see ``strips(_:behind:)``.
    static let pastStrip: CGFloat = 120

    /// Where what lies behind the items lies on the day: a past day's
    /// planned blocks, then the meetings of `skipped`, which he is not going to.
    func behindSpans(_ skipped: [DayTimeline.Item]) -> [(start: Date, end: Date)] {
        (past?.blocks.map(span(of:)) ?? []) + skipped.map { ($0.start, $0.end) }
    }

    /// What lies behind the items and the plan, each across the whole
    /// `width`: a past day's plan, see ``PastPlannedItem``, over the meetings
    /// of `skipped`, see ``SkippedMeetingItem``, read by VoiceOver with
    /// `priorities`, one each in the order of ``behindSpans(_:)``, among the
    /// items. Those that overlap one another put their words side by side,
    /// each in its own ``pastStrip``, in the order of their lanes.
    @ViewBuilder
    func behindLayer(_ skipped: [DayTimeline.Item], priorities: [Double], width: CGFloat) -> some View {
        let blocks = past?.blocks ?? []
        let spans = behindSpans(skipped)
        let places = Self.places(ofUnsorted: spans)
        let whole = Place(lane: 0, lanes: 1, priority: 0)
        // Before a plan's outline, which then stays in sight over the meeting.
        ForEach(Array(skipped.enumerated()), id: \.element.id) { index, item in
            let place = places[blocks.count + index]
            let slot = slot(from: item.start, to: item.end, in: whole, width: width)
            let attendance = attendance(item)
            SkippedMeetingItem(
                item: item, height: slot.height, stripsAfter: place.lanes - 1 - place.lane, attendance: attendance,
                isSelected: isSelected(item),
            )
            .overlay { FocusOutline(isFocused: isChosen(item), height: slot.height) }
            .meetingMenu(nil, attendance)
            .frame(width: slot.width, height: slot.height)
            .offset(x: slot.minX, y: slot.minY)
            .accessibilitySortPriority(priorities[blocks.count + index])
        }
        ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
            let place = places[index]
            let slot = slot(from: spans[index].start, to: spans[index].end, in: whole, width: width)
            PastPlannedItem(block: block, height: slot.height, stripsAfter: place.lanes - 1 - place.lane)
                .frame(width: slot.width, height: slot.height, alignment: .top)
                .offset(x: slot.minX, y: slot.minY)
                .accessibilitySortPriority(priorities[index])
        }
    }

    /// Where `block` lies on the day, its planned time clipped to the day.
    func span(of block: PastPlan.Block) -> (start: Date, end: Date) {
        let start = min(max(block.interval.start, timeline.bounds.start), timeline.bounds.end)
        return (start, max(start, min(block.interval.end, timeline.bounds.end)))
    }

    /// How many strips each of `spans` leaves free at its right for the
    /// words of what lies `behind`: none, unless it lies in a run of spans
    /// that overlap one another, as ``places(ofUnsorted:)`` groups them into
    /// lanes, that meets one of `behind`. Such a run leaves one ``pastStrip``
    /// for each lane of the most lanes that what it meets behind takes, so
    /// their words stay whole, and the others take the whole width. Each time
    /// counts as the minute it lies in, as the lanes read it, so a span that
    /// only touches what lies behind leaves no strip.
    static func strips(_ spans: [(start: Date, end: Date)], behind: [(start: Date, end: Date)]) -> [Int] {
        let spans = spans.map { (start: $0.start.startOfMinute, end: $0.end.startOfMinute) }
        let behind = behind.map { (start: $0.start.startOfMinute, end: $0.end.startOfMinute) }
        let lanes = places(ofUnsorted: behind).map(\.lanes)
        var result = Array(repeating: 0, count: spans.count)
        var run: [Int] = []
        var runEnd = Date.distantPast
        func closeRun() {
            guard let first = run.first else { return }
            let strips = behind.indices
                .filter { behind[$0].start < runEnd && behind[$0].end > spans[first].start }
                .map { lanes[$0] }.max() ?? 0
            for index in run {
                result[index] = strips
            }
            run = []
        }
        for index in spans.indices.sorted(by: { (spans[$0].start, $0) < (spans[$1].start, $1) }) {
            if spans[index].start >= runEnd {
                closeRun()
            }
            run.append(index)
            runEnd = max(runEnd, spans[index].end)
        }
        closeRun()
        return result
    }
}

/// The sample's planned day of `-DontBurnSamplePlan history`, seven days
/// before the fixed time, with every sample calendar counted.
@MainActor
private func historyPlanPreview() -> some View {
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    let day = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(day, in: .current, events: SampleData.meetings(on: day, in: .current), choices: counted)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    return ModelContainer.sample.flatMap { container -> HistoryPlanView? in
        let context = container.mainContext
        guard (try? SamplePlan.history.seedHistory(into: context, now: now, calendar: .current)) != nil,
              let log = try? DayLog(day: day, in: context, now: now, calendar: .current),
              let past = try? PastPlan(meetings, log: log, workingHours: .standard, in: context, now: now),
              let timeline = try? DayTimeline(
                  day: day, entries: log.items, meetings: meetings, choices: counted, in: context, now: now,
                  calendar: .current,
              )
        else { return nil }
        return HistoryPlanView(timeline: timeline, past: past, now: now)
    }
    .frame(width: 760, height: 560)
}

#Preview {
    historyPlanPreview()
}
