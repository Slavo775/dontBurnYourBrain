@testable import DontBurnCore
import Foundation
import Testing

// Card #110's rules that need no store: rounding to a workspace's step, the
// hours he types, the days the review can show and the comment's length.
// Card #179 adds the comment he types over the notes a row offers.

/// A step in minutes, a tracked time in minutes, and what goes to the tracker.
private struct Rounding: Sendable {
    let step: Int
    let tracked: Int
    let rounded: Int

    init(_ step: Int, _ tracked: Int, _ rounded: Int) {
        self.step = step
        self.tracked = tracked
        self.rounded = rounded
    }
}

private let roundings = [
    // The owner's examples, and the sample review's rows.
    Rounding(15, 191, 195), Rounding(15, 109, 105), Rounding(15, 181, 180),
    Rounding(15, 91, 90), Rounding(15, 53, 60), Rounding(15, 23, 30),
    // Under half a step is 0:00, half a step and more is a whole one.
    Rounding(15, 0, 0), Rounding(15, 7, 0), Rounding(15, 8, 15), Rounding(15, 22, 15),
    Rounding(15, 1440, 1440),
    Rounding(30, 14, 0), Rounding(30, 15, 30), Rounding(30, 44, 30), Rounding(30, 45, 60),
    Rounding(60, 29, 0), Rounding(60, 30, 60), Rounding(60, 89, 60), Rounding(60, 90, 120),
    Rounding(10, 4, 0), Rounding(10, 5, 10), Rounding(10, 14, 10), Rounding(10, 15, 20),
    Rounding(6, 2, 0), Rounding(6, 3, 6), Rounding(6, 8, 6), Rounding(6, 9, 12),
    Rounding(5, 2, 0), Rounding(5, 3, 5), Rounding(5, 62, 60), Rounding(5, 63, 65),
    // A step of one minute, or none, rounds nothing.
    Rounding(1, 37, 37), Rounding(0, 37, 37), Rounding(-15, 37, 37),
]

@Test(arguments: roundings)
private func `each step rounds to its nearest multiple, a tie upward`(row: Rounding) {
    #expect(TimeReview.rounded(wholeMinutes(row.tracked), toStep: row.step) == wholeMinutes(row.rounded))
}

@Test func `rounding reads whole minutes only, and a time below zero rounds to zero`() {
    // 7:59 is 7 whole minutes, under half of 15.
    #expect(TimeReview.rounded(wholeMinutes(7) + 59, toStep: 15) == 0)
    #expect(TimeReview.rounded(wholeMinutes(8), toStep: 15) == wholeMinutes(15))
    #expect(TimeReview.rounded(-wholeMinutes(20), toStep: 15) == 0)
}

/// What he types, and the minutes it names, or `nil` for none.
private let typings: [(text: String, minutes: Int?)] = [
    ("3:15", 195), ("03:15", 195), (" 1:30 ", 90), ("2", 120), ("0", 0), ("0:00", 0), ("0:07", 7),
    ("24", 1440), ("24:00", 1440), ("24:01", nil), ("25", nil), ("99:00", nil), ("100", nil),
    ("3:5", nil), ("3:60", nil), ("3:", nil), (":30", nil), ("1:30:00", nil), ("1.5", nil), ("1,5", nil),
    ("-1", nil), ("+1", nil), ("", nil), (" ", nil), ("abc", nil), ("1h", nil), ("１:00", nil),
]

@Test(arguments: typings)
func `typed hours are read as h:mm or whole hours, up to 24:00, and anything else is no time`(
    row: (text: String, minutes: Int?),
) {
    #expect(TimeReview.time(typed: row.text) == row.minutes.map(wholeMinutes))
}

/// What he types over the shown time, in seconds, and the minutes it
/// changes it to, or `nil` when it changes nothing.
private struct TypingOver: Sendable {
    let text: String
    let shown: TimeInterval
    let minutes: Int?

    init(_ text: String, over shown: TimeInterval, _ minutes: Int?) {
        self.text = text
        self.shown = shown
        self.minutes = minutes
    }
}

private let typingsOver = [
    // The shown text itself, as the field writes it back on focus, and the same minutes written another way.
    TypingOver("0:45", over: 2700, nil), TypingOver("2", over: 7200, nil), TypingOver("2:00", over: 7200, nil),
    TypingOver(" 1:30 ", over: 5400, nil), TypingOver("01:30", over: 5400, nil), TypingOver("0", over: 0, nil),
    TypingOver("0:00", over: 0, nil), TypingOver("24", over: 86400, nil),
    // Text that names no time.
    TypingOver("", over: 2700, nil), TypingOver(" ", over: 2700, nil), TypingOver("abc", over: 2700, nil),
    TypingOver("1:60", over: 2700, nil), TypingOver("25:00", over: 2700, nil), TypingOver("24:01", over: 86400, nil),
    TypingOver("1.5", over: 5400, nil),
    // Another time, down to none and up to the maximum.
    TypingOver("1:00", over: 2700, 60), TypingOver("0:00", over: 900, 0), TypingOver("0", over: 900, 0),
    TypingOver("0:46", over: 2700, 46), TypingOver("0:01", over: 0, 1), TypingOver("24:00", over: 86340, 1440),
    // A shown time that is not whole minutes compares by its whole minutes, rounded down.
    TypingOver("0:45", over: 2712, nil), TypingOver("0:45", over: 2759, nil), TypingOver("0:46", over: 2759, 46),
    TypingOver("0:44", over: 2712, 44),
]

@Test(arguments: typingsOver)
private func `typed hours change the shown time only when they name other whole minutes`(row: TypingOver) {
    #expect(TimeReview.change(typed: row.text, over: row.shown) == row.minutes.map(wholeMinutes))
}

/// What he types in a row's comment field over the notes the row offers,
/// and the comment that keeps as his own, empty for none.
private struct CommentOver: Sendable {
    let text: String
    let offered: String
    let kept: String

    init(_ text: String, over offered: String, _ kept: String) {
        self.text = text
        self.offered = offered
        self.kept = kept
    }
}

private let commentsOver = [
    // The offered notes themselves, as the field writes them back on focus, and an emptied field keep none.
    CommentOver("Note two", over: "Note two", ""), CommentOver("", over: "Note two", ""), CommentOver("", over: "", ""),
    CommentOver("Review the checkout PR; Fix the cart total", over: "Review the checkout PR; Fix the cart total", ""),
    // Any other text is his own, exactly as typed, a space or a letter's case included.
    CommentOver("Note twox", over: "Note two", "Note twox"), CommentOver("Note tw", over: "Note two", "Note tw"),
    CommentOver("Checkout fixed", over: "", "Checkout fixed"), CommentOver("Note two ", over: "Note two", "Note two "),
    CommentOver(" Note two", over: "Note two", " Note two"), CommentOver("note two", over: "Note two", "note two"),
    CommentOver("Review the checkout PR", over: "Review the checkout PR; Fix the cart total", "Review the checkout PR"),
]

@Test(arguments: commentsOver)
private func `a comment typed over the offered notes is his own only when it differs from them`(row: CommentOver) {
    #expect(TimeReview.comment(typed: row.text, over: row.offered) == row.kept)
}

@Test func `a comment over the limit is cut before it is compared with the offered notes`() {
    let filled = String(repeating: "a", count: TimeReview.commentLimit)

    #expect(TimeReview.comment(typed: filled + "b", over: "Note two") == filled)
    #expect(TimeReview.comment(typed: filled + "b", over: filled).isEmpty)
    #expect(TimeReview.comment(typed: filled, over: filled).isEmpty)
    // A family of eleven units does not fit after limit - 10 units, so the cut text is the offered one.
    let roomForTen = String(repeating: "a", count: TimeReview.commentLimit - 10)
    #expect(TimeReview.comment(typed: roomForTen + "👨‍👩‍👧‍👦", over: roomForTen).isEmpty)
}

@Test func `the review steps to the next day only up to today`() {
    let now = local(12, 4, 1, 55)
    let today = local(12, 4)

    #expect(TimeReview.day(after: local(12, 3, 18), now: now, calendar: prague) == today)
    #expect(TimeReview.day(after: local(12, 1), now: now, calendar: prague) == local(12, 2))
    #expect(TimeReview.day(after: today, now: now, calendar: prague) == nil)
    #expect(TimeReview.day(after: local(12, 4, 23, 59), now: now, calendar: prague) == nil)
    #expect(TimeReview.day(after: local(12, 9), now: now, calendar: prague) == nil)
    // The day the clocks go back has 25 hours, and the next day still starts at midnight.
    #expect(TimeReview.day(after: local(10, 25, 12), now: now, calendar: prague) == local(10, 26))
}

@Test func `a comment is cut at Jira's 32,767 UTF-16 units and keeps whole characters`() {
    let limit = TimeReview.commentLimit
    let filled = String(repeating: "a", count: limit)

    #expect(limit == 32767)
    #expect(TimeReview.capped(filled) == filled)
    #expect(TimeReview.capped(filled + "b") == filled)
    let note = "Checkout, \"the redirect\" again\nthen the notes"
    #expect(TimeReview.capped(note) == note)
    #expect(TimeReview.capped("").isEmpty)

    // An emoji is two units: it fits whole, or it is left out whole.
    let roomForTwo = String(repeating: "a", count: limit - 2)
    #expect(TimeReview.capped(roomForTwo + "😀").utf16.count == limit)
    let roomForOne = String(repeating: "a", count: limit - 1)
    #expect(TimeReview.capped(roomForOne + "😀") == roomForOne)
    // A family is one character of eleven units, and is never split.
    let family = "👨‍👩‍👧‍👦"
    #expect(family.utf16.count == 11)
    let roomForTen = String(repeating: "a", count: limit - 10)
    #expect(TimeReview.capped(roomForTen + family) == roomForTen)
}
