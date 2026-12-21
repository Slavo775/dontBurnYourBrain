import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #193: the day's list and the timeline show a planned block's note
// through `shownNote`, so a note stored with line breaks or surrounding
// spaces shows as one line in both, and a blank one shows as none, with no
// ", " left after the project.
// Card #194: an entry's row in the day's list shows, hovers and speaks its
// note through `DayLog.Item.shownNote`, so a note saved with line breaks
// before card #177 shows as one line, and a blank one as none.

@Test(arguments: [
    ("Review the checkout PR", "Review the checkout PR"),
    ("  Review the\ncheckout PR ", "Review the checkout PR"),
    ("\nReview the\r\n\ncheckout PR\n", "Review the checkout PR"),
    ("   ", nil),
    (" \n\t\n ", nil),
    ("", nil),
] as [(String, String?)])
func `a shown note is one trimmed line, and a blank note shows as none`(note: String, shown: String?) {
    #expect(note.shownNote == shown)
}

@MainActor
@Test func `an entry's note in the day's list is its stored note on one line, and a blank note is none`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let day = calendar.startOfDay(for: Sample.start)
    let container = try ModelStore.inMemory()
    let context = container.mainContext
    let acme = Workspace(name: "Acme", color: .teal)
    context.insert(acme)
    // Stored as notes were before card #177 saved them on one line.
    let notes = ["Release\nchecklist", "Checkout, \"the redirect\" again\r\nthen the notes\n", " \n\t ", ""]
    for (hour, note) in notes.enumerated() {
        let start = day.addingTimeInterval(TimeInterval((9 + hour) * 3600))
        context.insert(TimeEntry(workspace: acme, start: start, end: start.addingTimeInterval(1800), note: note))
    }
    try context.save()

    let log = try DayLog(day: day, in: context, now: day.addingTimeInterval(20 * 3600), calendar: calendar)

    #expect(log.items.map(\.shownNote) == [
        "Release checklist", "Checkout, \"the redirect\" again then the notes", nil, nil,
    ])
}

/// Card #236: a task's intervals give the note the same way, as the interval's
/// row, its help and its spoken label read it.
@MainActor
@Test func `a task's interval shows its stored note on one line, and a blank note as none`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let day = calendar.startOfDay(for: Sample.start)
    let container = try ModelStore.inMemory()
    let context = container.mainContext
    let globex = Workspace(name: "Globex", color: .indigo)
    let dataPlatform = Project(name: "Data platform", workspace: globex)
    dataPlatform.usesOwnTasks = true
    context.insert(globex)
    context.insert(dataPlatform)
    let task = try OwnTaskRoster(context: context).create(
        title: "Retry the nightly import", reference: "GLX-101", in: dataPlatform,
    )
    // Stored over several lines, as notes were saved before card #177, oldest first.
    let notes = ["Retry the import\nthree times", "Three tries,\r\n\na minute apart\n", " \n\t ", ""]
    for (hour, note) in notes.enumerated() {
        let start = day.addingTimeInterval(TimeInterval((9 + hour) * 3600))
        let entry = TimeEntry(workspace: globex, start: start, end: start.addingTimeInterval(1800), note: note)
        context.insert(entry)
        try entry.assign(dataPlatform)
        try entry.link(task.issue)
    }
    try context.save()

    let intervals = try OwnTaskIntervals(task, in: context, now: day.addingTimeInterval(20 * 3600), calendar: calendar)
    let items = intervals.rows.compactMap { row in
        if case let .entry(item) = row {
            item
        } else {
            nil
        }
    }

    #expect(intervals.rows.count == notes.count)
    // Newest first.
    #expect(items.map(\.shownNote) == [nil, nil, "Three tries, a minute apart", "Retry the import three times"])
}
