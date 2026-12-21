import DontBurnCore
import SwiftUI

// Free time on Today's timeline, which a click or a drag fills: the form of
// a new block or break opens on the time chosen. See ``TimelinePlan``.

/// A free stretch of the day, from now or later to the next item or the
/// day's end. Its parts in the working time are drawn dashed: "30 min free,
/// click to add a block". The rest is not drawn, and takes a click or a drag
/// as well. A click opens the form of a new item at the quarter hour it
/// hit, and a drag, in steps of ``DayPlanner/step``, draws the item's time,
/// shown with its start and end while it lasts, and opens the form with it
/// on release. The keys' selection shows the same way.
/// VoiceOver adds a block or a break at its start from its actions.
struct OpeningItem: View {
    let opening: PlanningDay.Opening
    let height: CGFloat
    let plan: TimelinePlan

    /// The time a drag draws while it lasts, or `nil`.
    @GestureState private var drawing: DateInterval?

    var body: some View {
        let isChosen = plan.isChosen(.opening(opening.id))
        ZStack(alignment: .topLeading) {
            ForEach(opening.workingParts, id: \.start) { part in
                FreeTime(interval: part, height: height(of: part))
                    .offset(y: top(of: part.start))
            }
            if let span = drawing ?? (isChosen ? plan.choice.selection : nil) {
                SelectionView(span: span, height: height(of: span))
                    .offset(y: top(of: span.start))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 3).updating($drawing) { value, state, _ in
            state = opening.span(from: time(at: value.startLocation.y), to: time(at: value.location.y))
        }.onEnded { value in
            let press = time(at: value.startLocation.y), pointer = time(at: value.location.y)
            plan.add(plan.choice.draw(from: press, to: pointer, in: opening))
        })
        .onTapGesture { location in
            plan.add(plan.choice.click(at: time(at: location.y), in: opening))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(plan.choice.item == .opening(opening.id) ? .isSelected : [])
        .accessibilityLabel(spokenLabel)
        .accessibilityAction { plan.add(plan.choice.ask(opening, isBreak: false)) }
        .accessibilityActions {
            // SwiftUI hands these actions to the accessibility API last first,
            // so the reversed order reads "Add block…" first.
            Button("Add break…") { plan.add(plan.choice.ask(opening, isBreak: true)) }
            Button("Add block…") { plan.add(plan.choice.ask(opening, isBreak: false)) }
        }
        // A drag may reach over a planned block into the next free stretch, so
        // the time it draws, and the selection it leaves chosen, lie above that
        // stretch's dashed outline and words.
        .zIndex(drawing != nil || isChosen ? 1 : 0)
    }

    /// Each of the opening's ``PlanningDay/Opening/parts`` as it is drawn,
    /// such as "15 min free, from 16:45 to 17:00, then outside working hours
    /// until the end of the day", and the keys' selection when there is one.
    private var spokenLabel: Text {
        var stretch: Text?
        for part in opening.parts {
            let words = spokenWords(of: part, isFirst: stretch == nil)
            stretch = stretch.map { Text("\($0), then \(words)") } ?? words
        }
        let label = stretch ?? Text(verbatim: "")
        guard plan.choice.item == .opening(opening.id), let selection = plan.choice.selection else { return label }
        return Text("\(label), chosen \(timeRange(selection.start, selection.end))")
    }

    /// One part as it is drawn: a dashed one as ``freeWords(_:endsTheDay:)``
    /// says, a plain one "Outside working hours, from 0:00 to 7:00". A plain
    /// part after the first starts where the one before ended, so at the
    /// day's end it reads "outside working hours until the end of the day".
    private func spokenWords(of part: PlanningDay.OpeningPart, isFirst: Bool) -> Text {
        if part.isDashed {
            return freeWords(part.interval, endsTheDay: part.endsTheDay)
        }
        let from = timeOfDay(part.interval.start), until = timeOfDay(part.interval.end)
        return switch (isFirst, part.endsTheDay) {
        case (true, false): Text("Outside working hours, from \(from) to \(until)")
        case (true, true): Text("Outside working hours, from \(from) to the end of the day")
        case (false, false): Text("outside working hours, from \(from) to \(until)")
        case (false, true): Text("outside working hours until the end of the day")
        }
    }

    /// Where `date` lies below the item's top, which is 1 pt below its start,
    /// so a part drawn there keeps the 1 pt the timeline leaves between items.
    private func top(of date: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(opening.interval.start) / 3600) * TodayTimeline.hourHeight
    }

    /// The height `interval` is drawn at, 1 pt off each end, as the timeline draws an item.
    private func height(of interval: DateInterval) -> CGFloat {
        max(top(of: interval.end) - top(of: interval.start) - 2, 3)
    }

    /// The time at `offset` points below the item's top. The view maps the
    /// pointer to a time, and ``PlanningDay/Opening/span(from:to:)`` does the rest.
    private func time(at offset: CGFloat) -> Date {
        opening.interval.start.addingTimeInterval(TimeInterval((offset + 1) / TodayTimeline.hourHeight * 3600))
    }
}

/// How long `interval` is between the times Today shows for it, as "30 min"
/// or "1 hr, 30 min", see ``Foundation/DateInterval/inWholeMinutes``.
func freeLength(_ interval: DateInterval) -> String {
    Duration.seconds(interval.inWholeMinutes.duration)
        .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
}

/// Free time as VoiceOver reads it: "2 hrs free, from 15:00 to 17:00", or
/// "7 hrs, 15 min free, from 16:45 to the end of the day" when `interval`
/// ends the day, as ``PlanningDay/Opening/endsTheDay`` says.
func freeWords(_ interval: DateInterval, endsTheDay: Bool) -> Text {
    let free = freeLength(interval), from = timeOfDay(interval.start)
    return endsTheDay
        ? Text("\(free) free, from \(from) to the end of the day")
        : Text("\(free) free, from \(from) to \(timeOfDay(interval.end))")
}

/// A part of a free stretch in the working time, as the prototype's `b add`:
/// a dashed outline in the muted ink, "30 min free, click to add a block" in
/// the middle.
private struct FreeTime: View {
    let interval: DateInterval
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: min(8, height / 2))
            .strokeBorder(Color.muted, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .overlay {
                if height >= 8 {
                    Text("\(freeLength(interval)) free, click to add a block")
                        // The outline of a 15-minute gap, and an hour's line, break around the words.
                        .background(Color.surface.padding(.horizontal, -4))
                        .planLine(height: height)
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                }
            }
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

/// The time a drag draws, or the keys' selection, drawn alike: the free
/// stretch's dashed outline in ink, with its start and end. Unlike the
/// chosen item's focus outline, it shows when the window is not the key
/// window too, so the stretch's outline is never hidden under a bare fill.
private struct SelectionView: View {
    let span: DateInterval
    let height: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(8, height / 2))
        Color.surface
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Color.ink, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            .overlay {
                if height >= 8 {
                    Text(verbatim: timeRange(span.start, span.end))
                        .monospacedDigit()
                        .planLine(height: height)
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                }
            }
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The timeline's 12.5 pt line, or a 9 pt one in a plan's item too short
    /// for it, under about 19 minutes, so a 15-minute block or gap still says
    /// what it is in its own place, and nothing moves on screen. Raised a
    /// point, so its descenders stay inside the item as its capitals do.
    func planLine(height: CGFloat) -> some View {
        let isCompact = height < 14
        return font(.system(size: isCompact ? 9 : 12.5)).offset(y: isCompact ? -1 : 0)
    }
}

/// The keyboard focus on a plan's item, drawn in the item's own shape, and
/// only in the key window, as the system draws its ring. The system's ring
/// kept an earlier size after the plan changed, so it stood taller than the
/// gap it marked.
struct FocusOutline: View {
    let isFocused: Bool
    let height: CGFloat

    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if isFocused, activeState == .key {
            RoundedRectangle(cornerRadius: min(8, height / 2))
                .strokeBorder(Color.accentColor, lineWidth: 2)
        }
    }
}
