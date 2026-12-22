@testable import DontBurnCore
import Foundation
import Testing

// Card #182: whether Today shows its day on the timeline or as the list, as
// the day opens, as the switch chose, and after each way a day is reached,
// read in Prague on Thursday 10 December 2026 at 9:05 unless a test says otherwise.

private let thursday = local(12, 10, 9, 5)

/// The inputs a day opens with, as (a calendar counts, the day has a plan):
/// neither, a calendar alone, a plan alone, and both. For an earlier day the
/// plan is one that compares.
private let inputs = [(false, false), (true, false), (false, true), (true, true)]

/// Whether `opening` shows the timeline for each of ``inputs`` on a day of `kind`.
private func timelines(_ opening: DayOpening, on kind: ShownDay.Kind) -> [Bool] {
    inputs.map { opening.showsTimeline(on: kind, calendarCounts: $0.0, hasPlan: $0.1) }
}

/// Today's shown day and its view at `now`, as `DayView` and its day buttons
/// hold them: a press that ``ShownDay`` takes goes on to ``DayOpening`` with
/// the kind of the day it reached.
private struct Today {
    var shown = ShownDay()
    var opening = DayOpening()
    var now = thursday

    mutating func press(_ intent: ShownDay.Intent) {
        guard shown.press(intent, at: now, in: prague) else { return }
        opening.press(intent, reaching: kind)
    }

    var kind: ShownDay.Kind {
        shown.kind(at: now, in: prague)
    }

    /// Whether the timeline shows for each of ``inputs`` on the shown day.
    var timelinesShown: [Bool] {
        timelines(opening, on: kind)
    }

    /// Whether the timeline shows with no calendar and no plan.
    var showsTimelineAlone: Bool {
        opening.showsTimeline(on: kind, calendarCounts: false, hasPlan: false)
    }
}

@Test
func `a day opens on its timeline while a calendar counts or it has a plan, an earlier day while its plan compares`() {
    let opening = DayOpening()

    #expect(timelines(opening, on: .today) == [false, true, true, true])
    #expect(timelines(opening, on: .later) == [false, true, true, true])
    #expect(timelines(opening, on: .past) == [false, false, true, true])
}

@Test(arguments: [ShownDay.Kind.past, .today, .later])
func `whether the day has a plan is read only when neither the choice nor a counting calendar decides`(
    kind: ShownDay.Kind,
) {
    // Today's time-off bands ask on every tick, and reading the plan goes to the store.
    var reads = 0
    func hasPlan() -> Bool {
        reads += 1
        return true
    }
    var chosen = DayOpening()
    chosen.choose(showsList: true)

    _ = chosen.showsTimeline(on: kind, calendarCounts: false, hasPlan: hasPlan())
    let readsWithChoice = reads
    _ = DayOpening().showsTimeline(on: kind, calendarCounts: true, hasPlan: hasPlan())
    let readsWithCalendar = reads - readsWithChoice
    _ = DayOpening().showsTimeline(on: kind, calendarCounts: false, hasPlan: hasPlan())

    #expect(readsWithChoice == 0)
    // An earlier day does not read the calendar, so its plan decides.
    #expect(readsWithCalendar == (kind == .past ? 1 : 0))
    #expect(reads == readsWithChoice + readsWithCalendar + 1)
}

@Test func `a bar in History opens its day, earlier or today, by the rule`() {
    // Each opening is a new Today, with a new opening.
    let earlier = Today(shown: ShownDay(showing: local(12, 8, 15), at: thursday, in: prague))
    let today = Today(shown: ShownDay(showing: local(12, 10, 7), at: thursday, in: prague))

    #expect(earlier.kind == .past)
    #expect(earlier.timelinesShown == [false, false, true, true])
    #expect(today.kind == .today)
    #expect(today.timelinesShown == [false, true, true, true])
}

@Test func `an earlier day ignores whether a calendar counts, opened or reached by a step`() {
    var stepped = DayOpening()
    stepped.choose(showsList: false)
    stepped.press(.previousDay, reaching: .past)

    for opening in [DayOpening(), stepped] {
        for hasPlan in [false, true] {
            let withCalendar = opening.showsTimeline(on: .past, calendarCounts: true, hasPlan: hasPlan)
            let withoutCalendar = opening.showsTimeline(on: .past, calendarCounts: false, hasPlan: hasPlan)
            #expect(withCalendar == hasPlan)
            #expect(withoutCalendar == hasPlan)
        }
    }
}

@Test
func `with no calendar and no plan, ‹ gives an earlier day its list, › or Plan tomorrow a later day its timeline`() {
    var back = Today()
    back.press(.previousDay)
    var next = Today()
    next.press(.nextDay)
    var plan = Today()
    plan.press(.planNextWeekday)
    // The keys: ⇧⌘→ plans the next weekday, ⌘→ goes a day on. On Friday the plan button goes to Monday.
    var shiftKey = Today(now: local(12, 11, 9))
    shiftKey.press(ShownDay.Intent(rightArrowWithShift: true))
    var arrowKey = Today()
    arrowKey.press(ShownDay.Intent(rightArrowWithShift: false))

    #expect(back.kind == .past)
    #expect(!back.showsTimelineAlone)
    for later in [next, plan, shiftKey, arrowKey] {
        #expect(later.kind == .later)
        #expect(later.showsTimelineAlone)
    }
    #expect(shiftKey.shown.day(at: shiftKey.now, in: prague) == local(12, 14))
}

@Test(arguments: [ShownDay.Intent.previousDay, .nextDay, .planNextWeekday], [ShownDay.Kind.today, .later])
func `a step to today or a later day shows its timeline whatever it opens on, after List was chosen too`(
    intent: ShownDay.Intent, kind: ShownDay.Kind,
) {
    var list = DayOpening()
    list.choose(showsList: true)
    var timeline = DayOpening()
    timeline.choose(showsList: false)

    for var opening in [DayOpening(), list, timeline] {
        opening.press(intent, reaching: kind)
        #expect(timelines(opening, on: kind) == [true, true, true, true])
    }
}

@Test func `the next day after List was chosen on a later day still shows its timeline`() {
    var today = Today()
    today.press(.nextDay)
    today.opening.choose(showsList: true)
    #expect(today.timelinesShown == [false, false, false, false])

    today.press(.nextDay)

    #expect(today.shown.day(at: thursday, in: prague) == local(12, 12))
    #expect(today.timelinesShown == [true, true, true, true])
    // And ‹ back to today after List was chosen on the later day.
    today.opening.choose(showsList: true)
    today.press(.previousDay)
    today.press(.previousDay)
    #expect(today.kind == .today)
    #expect(today.timelinesShown == [true, true, true, true])
}

@Test(arguments: [ShownDay.Intent.previousDay, .nextDay])
func `a step to an earlier day forgets the choice, so the day opens as its plan compares`(intent: ShownDay.Intent) {
    for showsList in [false, true] {
        var opening = DayOpening()
        opening.choose(showsList: showsList)

        opening.press(intent, reaching: .past)

        #expect(opening == DayOpening())
        #expect(timelines(opening, on: .past) == [false, false, true, true])
    }
}

@Test func `the previous or next day reaching an earlier day opens it by its plan, whatever was chosen`() {
    var today = Today()
    today.press(.previousDay)
    today.opening.choose(showsList: false)
    today.press(.previousDay)
    #expect(today.kind == .past)
    #expect(today.timelinesShown == [false, false, true, true])

    today.opening.choose(showsList: true)
    today.press(.nextDay)

    #expect(today.shown.day(at: thursday, in: prague) == local(12, 9))
    #expect(today.timelinesShown == [false, false, true, true])
}

@Test
func `back to today keeps the choice: List chosen on an earlier day gives today's list, else it opens by the rule`() {
    var listChosen = Today()
    listChosen.press(.previousDay)
    listChosen.opening.choose(showsList: true)
    listChosen.press(.today)
    var nothingChosen = Today()
    nothingChosen.press(.previousDay)
    nothingChosen.press(.today)
    var timelineChosen = Today()
    timelineChosen.press(.previousDay)
    timelineChosen.opening.choose(showsList: false)
    timelineChosen.press(.today)

    #expect(listChosen.kind == .today)
    #expect(listChosen.timelinesShown == [false, false, false, false])
    #expect(nothingChosen.kind == .today)
    #expect(nothingChosen.timelinesShown == [false, true, true, true])
    #expect(timelineChosen.timelinesShown == [true, true, true, true])
}

@Test func `back to today from a later day keeps its timeline, or the list chosen there`() {
    var stepped = Today()
    stepped.press(.nextDay)
    stepped.press(.today)
    var listChosen = Today()
    listChosen.press(.planNextWeekday)
    listChosen.opening.choose(showsList: true)
    listChosen.press(.today)

    #expect(stepped.kind == .today)
    #expect(stepped.timelinesShown == [true, true, true, true])
    #expect(listChosen.kind == .today)
    #expect(listChosen.timelinesShown == [false, false, false, false])
}

@Test(arguments: [ShownDay.Kind.past, .today, .later])
func `back to today leaves the opening as it was`(kind: ShownDay.Kind) {
    var list = DayOpening()
    list.choose(showsList: true)
    var timeline = DayOpening()
    timeline.choose(showsList: false)

    for before in [DayOpening(), list, timeline] {
        var opening = before
        opening.press(.today, reaching: kind)
        #expect(opening == before)
    }
}

@Test func `the plan button on an earlier or a later day does nothing, and the view stays as chosen`() {
    var earlier = Today()
    earlier.press(.previousDay)
    earlier.opening.choose(showsList: true)
    var later = Today()
    later.press(.nextDay)
    later.opening.choose(showsList: true)

    for var today in [earlier, later] {
        let before = today

        today.press(.planNextWeekday)

        #expect(today.shown == before.shown)
        #expect(today.opening == before.opening)
        #expect(today.timelinesShown == [false, false, false, false])
    }
}

@Test(arguments: [ShownDay.Kind.past, .today, .later])
func `the switch shows what it chose on any day, whatever the day opens on`(kind: ShownDay.Kind) {
    var opening = DayOpening()

    opening.choose(showsList: true)
    #expect(timelines(opening, on: kind) == [false, false, false, false])
    opening.choose(showsList: false)
    #expect(timelines(opening, on: kind) == [true, true, true, true])
    opening.choose(showsList: true)
    #expect(timelines(opening, on: kind) == [false, false, false, false])
}

@Test(arguments: [ShownDay.Kind.past, .today, .later])
func `a change of the plan keeps the view it was made on`(kind: ShownDay.Kind) {
    var onTimeline = DayOpening()
    onTimeline.choose(showsList: true)
    var onList = DayOpening()

    // The last block removed on the timeline keeps it, and the first one planned from the list keeps the list.
    onTimeline.notePlanChange(onList: false)
    onList.notePlanChange(onList: true)

    #expect(timelines(onTimeline, on: kind) == [true, true, true, true])
    #expect(timelines(onList, on: kind) == [false, false, false, false])
}

@Test func `the choice holds as the clock passes midnight and a later day becomes today`() {
    var today = Today(now: local(12, 10, 23, 59))
    today.press(.nextDay)
    today.opening.choose(showsList: true)
    #expect(today.kind == .later)

    today.now = local(12, 11, 0, 1)

    #expect(today.kind == .today)
    #expect(today.timelinesShown == [false, false, false, false])
    today.opening.choose(showsList: false)
    #expect(today.timelinesShown == [true, true, true, true])
}

@Test func `a later day that midnight made today steps back to yesterday, which opens by its plan`() {
    var today = Today(now: local(12, 10, 23, 59))
    today.press(.nextDay)
    today.now = local(12, 11, 0, 1)
    #expect(today.kind == .today)

    today.press(.previousDay)

    #expect(today.shown.day(at: today.now, in: prague) == local(12, 10))
    #expect(today.kind == .past)
    #expect(today.timelinesShown == [false, false, true, true])
}
