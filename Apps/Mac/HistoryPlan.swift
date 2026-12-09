import DontBurnCore
import os
import SwiftData
import SwiftUI

// History compares a past day's plan with what happened: Today's timeline,
// read-only, with each planned block an outline at its planned time behind
// what was tracked, and the numbers beside it. Nothing here changes the plan.

/// History's past day, for ``DayView``: its plan against what happened.
@MainActor
struct PastDay {
    let context: ModelContext
    /// The days History read, with their meetings and Out of office entries.
    let meetings: [MeetingDay]
    let workingHours: WorkingHours

    /// The day of `log` on its timeline at `now`, with its plan behind what
    /// was tracked, when the plan compares, or `nil`. Also `nil` once the
    /// reason it could not be read is logged.
    func view(of log: DayLog, at now: Date) -> HistoryPlanView? {
        guard let (past, day) = plan(of: log, at: now), past.compares else { return nil }
        do {
            let timeline = try DayTimeline(
                day: log.day, entries: log.items, meetings: day, choices: day.choices, in: context, now: now,
                calendar: .current, workingHours: workingHours,
            )
            return HistoryPlanView(timeline: timeline, past: past, now: now)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read a past day's timeline: \(error.localizedDescription)")
            return nil
        }
    }

    /// Whether the plan of the day of `log` compares at `now`, so its header
    /// has the Timeline/List switch.
    func compares(_ log: DayLog, at now: Date) -> Bool {
        plan(of: log, at: now)?.0.compares == true
    }

    /// The plan of the day of `log` at `now`, with the day's meetings as
    /// History read them, or none for a day it has not read, as without a
    /// calendar, or `nil` once the reason it could not be read is logged.
    private func plan(of log: DayLog, at now: Date) -> (PastPlan, MeetingDay)? {
        let day = meetings.first { $0.bounds.start == log.day }
            ?? MeetingDay(log.day, in: .current, events: [], choices: CalendarChoices([]))
        do {
            return try (PastPlan(day, log: log, workingHours: workingHours, in: context, now: now), day)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
                .error("Could not read a past day's plan: \(error.localizedDescription)")
            return nil
        }
    }
}

/// A past day with a plan: its timeline with the plan behind what was
/// tracked, and its numbers beside it, or below it while the window is narrow.
struct HistoryPlanView: View {
    let timeline: DayTimeline
    let past: PastPlan
    let now: Date

    @State private var isNarrow = false

    var body: some View {
        let layout = isNarrow
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            TodayTimeline(timeline: timeline, now: now, workspaces: [], addMeeting: { _, _ in }, past: past)
            // As Today's summary: beside the timeline, or below it under a hairline.
            ComparisonRail(comparison: past.comparison, isCompact: isNarrow)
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
        .onGeometryChange(for: Bool.self) { $0.size.width < 620 } action: { isNarrow = $0 }
    }
}

/// History's Timeline/List switch for a day whose plan compares, at the top
/// of the day, since History's toolbar has no room left for it down to the
/// smallest window.
struct PastDaySwitch: View {
    @Binding var showsList: Bool

    var body: some View {
        Picker("Show", selection: $showsList) {
            Text("Timeline").tag(false)
            Text("List").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 28)
        .padding(.vertical, 8)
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
/// tracked, with "planned" or "missed" and its length at its right, where
/// the tracked items leave room. The outline and the words, not the color,
/// tell it from done work.
struct PastPlannedItem: View {
    let block: PastPlan.Block
    let height: CGFloat

    var body: some View {
        let color = block.isMissed ? Color.muted : block.block.workspace?.color.color ?? Color.muted
        let isShort = height < 32
        RoundedRectangle(cornerRadius: min(8, height / 2))
            .strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            .overlay(alignment: isShort ? .trailing : .topTrailing) {
                if height >= 8 {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) {
                            Text(verbatim: block.block.workspace?.name.shownName ?? "")
                                .fontWeight(.semibold)
                            state(withLength: true)
                        }
                        state(withLength: true)
                        state(withLength: false)
                    }
                    .font(.system(size: height < 14 ? 9 : 11))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.top, isShort ? 0 : 6)
                    .frame(width: TodayTimeline.pastStrip, alignment: .trailing)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(plannedSpokenLabel(
                block.block, from: block.interval.start, to: block.interval.end, isMissed: block.isMissed,
            ))
    }

    /// "planned" or "missed", with the planned length when `withLength`, such as "planned, 1 h 30".
    private func state(withLength: Bool) -> Text {
        let length = blockLength(Int(block.interval.duration / 60))
        if withLength {
            return block.isMissed ? Text("missed, \(length)") : Text("planned, \(length)")
        }
        return block.isMissed ? Text("missed") : Text("planned")
    }
}

extension TodayTimeline {
    /// A past day's plan behind the tracked items: each block at its planned
    /// time across the whole `width`, in lanes of their own, read by
    /// VoiceOver with `priorities`, one per block, among the items.
    @ViewBuilder
    func pastLayer(_ past: PastPlan, priorities: [Double], width: CGFloat) -> some View {
        let spans = past.blocks.map(span(of:))
        let places = Self.places(ofUnsorted: spans)
        ForEach(Array(past.blocks.enumerated()), id: \.element.id) { index, block in
            let slot = slot(from: spans[index].start, to: spans[index].end, in: places[index], width: width)
            PastPlannedItem(block: block, height: slot.height)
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
