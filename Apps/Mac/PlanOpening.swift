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
/// on release. The keys' selection shows outlined, with its times.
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
            if let drawing {
                SelectionView(span: drawing, height: height(of: drawing), isDrawing: true)
                    .offset(y: top(of: drawing.start))
            } else if isChosen, let selection = plan.choice.selection {
                SelectionView(span: selection, height: height(of: selection), isDrawing: false)
                    .offset(y: top(of: selection.start))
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
    }

    /// "2 hours free, from 15:00 to 17:00", and the keys' selection when there is one.
    private var spokenLabel: Text {
        let free = freeLength(opening.interval)
        let from = timeOfDay(opening.interval.start), until = timeOfDay(opening.interval.end)
        let stretch = Text("\(free) free, from \(from) to \(until)")
        guard plan.choice.item == .opening(opening.id), let selection = plan.choice.selection else { return stretch }
        return Text("\(stretch), chosen \(timeRange(selection.start, selection.end))")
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

/// How long `interval` is, in whole minutes, as "30 min" or "1 hr, 30 min".
private func freeLength(_ interval: DateInterval) -> String {
    Duration.seconds(Int(interval.duration) / 60 * 60)
        .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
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

/// The time a drag draws, as a dashed outline in ink, or the keys' selection,
/// outlined as the chosen item is, each with its start and end.
private struct SelectionView: View {
    let span: DateInterval
    let height: CGFloat
    let isDrawing: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(8, height / 2))
        Color.surface
            .clipShape(shape)
            .overlay {
                if isDrawing {
                    shape.strokeBorder(Color.ink, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                } else {
                    FocusOutline(isFocused: true, height: height)
                }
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
