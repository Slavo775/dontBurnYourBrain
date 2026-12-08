import DontBurnCore
import os
import SwiftData
import SwiftUI

// Planning the day on Today's timeline: a free gap adds a block, a planned
// block moves and changes its length by mouse, keys or VoiceOver, and opens
// its form. Every change goes through ``DayPlanner``, and a refused one
// snaps back and says why in one line. Nothing here starts a block.

/// A planned block or a free gap on the timeline, as the keys choose it.
enum PlanItemID: Hashable {
    case block(PersistentIdentifier)
    /// A gap, by its ``PlanningDay/Opening/id``.
    case opening(Date)
}

/// What the keys have chosen on the timeline, and a click too. Nothing at
/// first, so no key acts on a block or a gap before one is chosen.
struct PlanChoice: Equatable {
    /// The block or gap the keys act on, or `nil`.
    var item: PlanItemID?
    /// The gap whose popover is open, or `nil`.
    var asking: Date?
    /// The workspace the popover's arrow keys have chosen, by its place.
    var offer = 0
}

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
    /// What the keys and clicks have chosen.
    let choice: Binding<PlanChoice>
    /// Whether the timeline has the keyboard focus, so the chosen item is outlined.
    let isFocused: Bool
    /// The popover's keys, see ``TodayPlan``.
    let pressOffer: (KeyPress) -> KeyPress.Result

    /// The blocks and the gaps in time order, as the arrow keys go through them.
    var items: [PlanItemID] {
        let blocks = blocks.map { (start: $0.plannedStart, id: PlanItemID.block($0.id)) }
        return (blocks + openings.map { ($0.interval.start, PlanItemID.opening($0.id)) })
            .sorted { $0.start < $1.start }
            .map(\.id)
    }

    /// Whether `item` is outlined as the one the keys act on.
    func isChosen(_ item: PlanItemID) -> Bool {
        isFocused && choice.wrappedValue.item == item
    }

    /// The planned block `item` names, or `nil` for a gap or a block no longer planned.
    func block(_ item: PlanItemID?) -> TimeBlock? {
        guard case let .block(id) = item else { return nil }
        return blocks.first { $0.id == id }
    }

    /// Chooses `opening` and opens its popover, with its first workspace chosen.
    func ask(_ opening: PlanningDay.Opening) {
        choice.wrappedValue = PlanChoice(item: .opening(opening.id), asking: opening.id)
    }

    /// Where `item` lies on `day`, or `nil` when it is gone.
    func span(of item: PlanItemID, in day: DateInterval) -> (start: Date, end: Date)? {
        if let block = block(item) {
            return span(of: block, in: day)
        }
        return openings.first { .opening($0.id) == item }.map { ($0.interval.start, $0.interval.end) }
    }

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
    @State private var choice = PlanChoice()
    @FocusState private var isFocused: Bool

    var body: some View {
        let layout = isNarrow
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            TodayTimeline(timeline: timeline, now: now, workspaces: workspaces, addMeeting: addMeeting, plan: plan)
                // Where the keys choose and change the plan. With Keyboard navigation off Tab never
                // leaves the sidebar, so the timeline takes the focus when it shows and when its day
                // changes, and keeps it: the day changes within the same timeline. Nothing is chosen
                // then, so no key acts on a block before an arrow key.
                .focusable(interactions: .edit)
                .focused($isFocused)
                .focusEffectDisabled()
                .onKeyPress(phases: [.down, .repeat], action: press)
                .onAppear { isFocused = true }
                .onChange(of: timeline.bounds.start) {
                    choice = PlanChoice()
                    isFocused = true
                }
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
                choice.asking = nil
                act { planner, now in
                    let block = try planner.add(
                        offer.workspace, at: offer.start, minutes: offer.minutes, on: day, now: now,
                    )
                    // The new block is chosen, so the keys go on with it.
                    choice.item = .block(block.id)
                }
            },
            move: { block, minutes in
                act { try $0.move(block, to: block.plannedStart + TimeInterval(minutes * 60), on: day, now: $1) }
            },
            resize: { block, minutes in
                act { try $0.changeLength(of: block, to: block.plannedMinutes + minutes, on: day, now: $1) }
            },
            remove: { block in act { planner, _ in try planner.remove(block) } },
            open: { block in
                choice.item = .block(block.id)
                editing = block
            },
            choice: $choice, isFocused: isFocused, pressOffer: pressOffer,
        )
    }

    /// The timeline's keys while it has the focus. The arrow keys choose the
    /// block or gap before or after, ⌥ and an arrow key move the chosen block
    /// and ⇧ and an arrow key change its length, each by ``DayPlanner/step``.
    /// Delete removes it and chooses nothing. Return or Space opens its form,
    /// or the gap's popover. Escape chooses nothing. ⌘ keys pass on.
    private func press(_ key: KeyPress) -> KeyPress.Result {
        guard !key.modifiers.contains(.command) else { return .ignored }
        if choice.asking != nil {
            return pressOffer(key)
        }
        let chosen = choice.item.flatMap { plan.items.contains($0) ? $0 : nil }
        let block = plan.block(chosen)
        switch key.key {
        case .upArrow, .downArrow:
            return pressArrow(key, chosen: chosen)
        // The Delete key sends U+007F, Fn-Delete forward delete.
        case .delete, KeyEquivalent("\u{7F}"), .deleteForward:
            guard let block else { return .ignored }
            choice.item = nil
            plan.remove(block)
        case .return, .space:
            return open(chosen)
        case .escape:
            guard chosen != nil else { return .ignored }
            choice.item = nil
        default:
            return .ignored
        }
        return .handled
    }

    /// Opens the form of the `chosen` block, or the popover of the `chosen` gap.
    private func open(_ chosen: PlanItemID?) -> KeyPress.Result {
        if let block = plan.block(chosen) {
            plan.open(block)
        } else if let opening = plan.openings.first(where: { .opening($0.id) == chosen }) {
            plan.ask(opening)
        } else {
            return .ignored
        }
        return .handled
    }

    /// An arrow key: alone it chooses the item before or after `chosen`, or
    /// the first or the last, and with ⌥ or ⇧ it changes the chosen block.
    private func pressArrow(_ key: KeyPress, chosen: PlanItemID?) -> KeyPress.Result {
        let later = key.key == .downArrow
        let items = plan.items
        if key.modifiers.contains(.shift) || key.modifiers.contains(.option) {
            guard let block = plan.block(chosen) else { return .ignored }
            let minutes = later ? DayPlanner.step : -DayPlanner.step
            (key.modifiers.contains(.shift) ? plan.resize : plan.move)(block, minutes)
        } else {
            guard !items.isEmpty else { return .ignored }
            let index = chosen.flatMap(items.firstIndex)
                .map { later ? min($0 + 1, items.count - 1) : max($0 - 1, 0) }
            choice.item = items[index ?? (later ? 0 : items.count - 1)]
        }
        return .handled
    }

    /// The keys of an open popover, wherever they arrive: the arrow keys
    /// choose a workspace, Return or Space adds its block, Escape closes it.
    private func pressOffer(_ key: KeyPress) -> KeyPress.Result {
        guard let opening = plan.openings.first(where: { $0.id == choice.asking }) else { return .ignored }
        switch key.key {
        case .upArrow:
            choice.offer = max(choice.offer - 1, 0)
        case .downArrow:
            choice.offer = min(choice.offer + 1, max(opening.offers.count - 1, 0))
        case .return, .space:
            guard opening.offers.indices.contains(choice.offer) else { return .ignored }
            plan.add(opening.offers[choice.offer])
        case .escape:
            choice.asking = nil
        default:
            return .ignored
        }
        return .handled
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
