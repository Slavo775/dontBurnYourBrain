import DontBurnCore
import os
import SwiftData
import SwiftUI

// Planning the day on Today's timeline: a free gap adds a block, a planned
// block moves and changes its length by mouse, keys or VoiceOver, and opens
// its form. Every change goes through ``DayPlanner``, and a refused one
// snaps back and says why in one line. Nothing here starts a block.

/// What Today's timeline draws and does for the day's plan.
struct TimelinePlan {
    /// The planned blocks of the day, missed ones too.
    let blocks: [TimeBlock]
    /// The free gaps where a click adds a block.
    let openings: [PlanningDay.Opening]
    /// The working day, which another day than today opens scrolled to.
    let workingDay: DateInterval
    let add: (PlanningDay.BlockOffer) -> Void
    /// Moves a block by minutes, later when positive.
    let move: (TimeBlock, Int) -> Void
    /// Changes a block's length by minutes, longer when positive.
    let resize: (TimeBlock, Int) -> Void
    let remove: (TimeBlock) -> Void
    /// Opens a block's form.
    let open: (TimeBlock) -> Void

    /// Where each block and then each opening lies, clipped to `day`.
    func spans(in day: DateInterval) -> [(start: Date, end: Date)] {
        blocks.map { span(of: $0, in: day) } + openings.map { ($0.interval.start, $0.interval.end) }
    }

    /// Where `block` lies on `day`, from its planned start for its planned minutes.
    func span(of block: TimeBlock, in day: DateInterval) -> (start: Date, end: Date) {
        let end = block.plannedStart.addingTimeInterval(TimeInterval(max(block.plannedMinutes, 0) * 60))
        let start = min(max(block.plannedStart, day.start), day.end)
        return (start, max(start, min(end, day.end)))
    }
}

/// Today's timeline with the plan of the shown day, and the summary beside
/// it, or below it while the window is narrow. A refused change shows its
/// reason in one line under the timeline, and VoiceOver reads it out.
struct TodayPlan: View {
    let timeline: DayTimeline
    let planning: PlanningDay
    let now: Date
    /// The workspaces "Add as meeting" offers for a calendar with none.
    let workspaces: [Workspace]
    let context: ModelContext
    let fixedTime: Date?
    let addMeeting: (CalendarEvent, UUID) -> Void
    /// Called after each change of the plan he asks for, done or refused.
    let onPlan: () -> Void

    @State private var refusal: String?
    @State private var editing: TimeBlock?
    @State private var isNarrow = false

    var body: some View {
        let layout = isNarrow
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            TodayTimeline(timeline: timeline, now: now, workspaces: workspaces, addMeeting: addMeeting, plan: plan)
                // Each day opens scrolled to its own morning.
                .id(timeline.bounds.start)
                .overlay(alignment: .bottom) {
                    if let refusal {
                        Label {
                            Text(verbatim: refusal)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color.bad)
                        }
                        .font(.system(size: 12.5))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: .capsule)
                        .overlay {
                            Capsule().strokeBorder(Color.line)
                        }
                        .padding(.bottom, 10)
                    }
                }
            if let summary {
                // Beside the timeline the prototype's 236 pt, clear of the timeline's scroll bar
                // and level with its first hour. Below it, under a hairline, full width.
                PlanSummaryRail(summary: summary, isDayOff: planning.isDayOff, isCompact: isNarrow)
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
        // Narrower than this, the timeline beside the rail would be too narrow for two lanes.
        .onGeometryChange(for: Bool.self) { $0.size.width < 620 } action: { isNarrow = $0 }
        .sheet(item: $editing) { block in
            PlannedBlockForm(block: block, day: planning.plan.day, context: context, fixedTime: fixedTime) {
                onPlan()
            }
        }
    }

    /// The summary of the working day, or `nil` once the reason it could not be read is logged.
    private var summary: DayPlan.Summary? {
        do {
            return try planning.summary()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
                .error("Could not read the plan's summary: \(error.localizedDescription)")
            return nil
        }
    }

    private var plan: TimelinePlan {
        let day = planning.plan.day
        return TimelinePlan(
            blocks: planning.plan.blocks, openings: planning.openings, workingDay: planning.workingDay,
            add: { offer in
                act { _ = try $0.add(offer.workspace, at: offer.start, minutes: offer.minutes, on: day, now: $1) }
            },
            move: { block, minutes in
                act { try $0.move(block, to: block.plannedStart + TimeInterval(minutes * 60), on: day, now: $1) }
            },
            resize: { block, minutes in
                act { try $0.changeLength(of: block, to: block.plannedMinutes + minutes, on: day, now: $1) }
            },
            remove: { block in act { planner, _ in try planner.remove(block) } },
            open: { editing = $0 },
        )
    }

    /// Changes the plan with `change` at this moment, or keeps the reason it was refused.
    private func act(_ change: (DayPlanner, Date) throws -> Void) {
        do {
            try change(DayPlanner(context: context), fixedTime ?? .now)
            refusal = nil
        } catch {
            let reason = planRefusal(error)
            refusal = reason
            AccessibilityNotification.Announcement(reason).post()
        }
        onPlan()
    }
}

/// The sentence that says why a change of the plan was refused. A meeting
/// is named by its times only, never its title.
func planRefusal(_ error: any Error) -> String {
    switch error {
    case let error as DayPlanError:
        return error.sentence
    case ProjectAssignmentError.notTimeTracked:
        return String(localized: "This project's time is not tracked, so a block can't name it.")
    case ProjectAssignmentError.otherWorkspace:
        return String(localized: "This project belongs to another workspace.")
    case is IssueLinkError:
        return String(localized: "This issue doesn't fit the block's project.")
    default:
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "plan")
            .error("Could not change the plan: \(error.localizedDescription)")
        return String(localized: "The plan could not be changed.")
    }
}

extension DayPlanError {
    /// The sentence that tells the user why the plan refused.
    var sentence: String {
        switch self {
        case .invalidMinutes:
            String(localized: "That leaves the block no time.")
        case .startInPast:
            String(localized: "A block can't start in the past.")
        case .endInPast:
            String(localized: "A block can't end in the past.")
        case .outsideDay:
            String(localized: "A block has to stay inside its day.")
        case let .inTheWay(.meeting(time)):
            String(localized: "A meeting from \(timeOfDay(time.start)) to \(timeOfDay(time.end)) is in the way.")
        case let .inTheWay(.runningBlock(time)):
            String(localized: "The running block is in the way until \(timeOfDay(time.end)).")
        case let .inTheWay(.plannedBlock(time)):
            String(localized: "A planned block from \(timeOfDay(time.start)) to \(timeOfDay(time.end)) is in the way.")
        case .notPlanned:
            String(localized: "This block is no longer planned.")
        }
    }
}

extension TodayTimeline {
    /// The plan's blocks and openings, each in its place among the timeline's
    /// items. `places` holds the blocks' places, then the openings'.
    @ViewBuilder
    func planLayer(_ plan: TimelinePlan, places: ArraySlice<Place>, width: CGFloat) -> some View {
        let first = places.startIndex
        ForEach(Array(plan.blocks.enumerated()), id: \.element.id) { index, block in
            let place = places[first + index]
            let span = plan.span(of: block, in: timeline.bounds)
            let slot = slot(from: span.start, to: span.end, in: place, width: width)
            PlannedBlockItem(block: block, plan: plan, isMissed: block.isMissed(at: now), height: slot.height)
                .frame(width: slot.width, height: slot.height, alignment: .top)
                .offset(x: slot.minX, y: slot.minY)
                .accessibilitySortPriority(place.priority)
        }
        ForEach(Array(plan.openings.enumerated()), id: \.element.id) { index, opening in
            let place = places[first + plan.blocks.count + index]
            let slot = slot(from: opening.interval.start, to: opening.interval.end, in: place, width: width)
            OpeningItem(opening: opening, height: slot.height, add: plan.add)
                .frame(width: slot.width, height: slot.height)
                .offset(x: slot.minX, y: slot.minY)
                .accessibilitySortPriority(place.priority)
        }
    }

    /// A span's lane, how many lanes its group has, and its priority for
    /// VoiceOver, which reads the spans in time order.
    struct Place {
        let lane: Int
        let lanes: Int
        let priority: Double
    }

    /// The ``Place`` of each of `spans`, in any order, after ``places(of:)``.
    /// Spans that start together keep their order.
    static func places(ofUnsorted spans: [(start: Date, end: Date)]) -> [Place] {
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

/// Whether `day` lies after the day that holds `now`.
func isLater(_ day: Date, than now: Date) -> Bool {
    day >= MeetingDay.bounds(ofDayContaining: now, in: .current).end
}

extension MeetingDay {
    /// The meetings and Out of office entries of the day that holds `day`:
    /// `today` or `later`, as the calendars last gave them, when it is
    /// theirs, otherwise none, as without a calendar.
    static func shown(on day: Date, today: MeetingDay?, later: MeetingDay?) -> MeetingDay {
        let bounds = bounds(ofDayContaining: day, in: .current)
        return [today, later].compactMap(\.self).first { $0.bounds == bounds }
            ?? MeetingDay(day, in: .current, events: [], choices: CalendarChoices([]))
    }
}

/// Reads the meetings of a later day Today plans into `meetings`, and again
/// at each change of the calendars, as today's follow them. With no
/// calendar, or none that counts, the day has none.
struct LaterMeetings: ViewModifier {
    /// The later day, or `nil` while Today shows today.
    let day: Date?
    @Binding var meetings: MeetingDay?

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    /// What a new reading waits for: another day, or another reading of the calendars.
    private struct Reading: Equatable {
        let day: Date?
        let readings: Int?
    }

    func body(content: Content) -> some View {
        content.task(id: Reading(day: day, readings: calendars?.readings)) {
            guard let day, let calendars else { return }
            do {
                let bounds = MeetingDay.bounds(ofDayContaining: day, in: .current)
                meetings = try await calendars.days(in: bounds, calendar: .current).first
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                    .error("Could not read a later day's meetings: \(error.localizedDescription)")
                meetings = nil
            }
        }
    }
}

/// The sample day planned on its timeline, with every sample calendar counted.
@MainActor
private func planPreview() -> some View {
    let now = Date(timeIntervalSince1970: 1_768_466_490)
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(now, in: .current, events: SampleData.meetings(on: now, in: .current), choices: counted)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    return ModelContainer.sample.flatMap { container -> TodayPlan? in
        let context = container.mainContext
        guard let log = try? DayLog(day: now, in: context, now: now, calendar: .current),
              let planning = try? PlanningDay(meetings, workingHours: .standard, in: context, now: now),
              let timeline = try? DayTimeline(
                  day: now, entries: log.items, meetings: meetings, choices: counted, in: context, now: now,
                  calendar: .current, workingHours: .standard,
              )
        else { return nil }
        return TodayPlan(
            timeline: timeline, planning: planning, now: now, workspaces: [], context: context, fixedTime: now,
            addMeeting: { _, _ in }, onPlan: {},
        )
    }
    .frame(width: 760, height: 560)
}

#Preview {
    planPreview()
}
