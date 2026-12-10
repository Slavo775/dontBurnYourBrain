@testable import DontBurnCore
import Foundation
import Testing

// Card #177: a note is one line, a break's note is cut to its limit, and
// "Break for" offers his last three distinct notes, newest first. Keys on
// "Break for" start a break at once unless the note field has the focus.

// MARK: - A saved note

@Test(arguments: [
    ("Lunch", "Lunch"),
    ("  Lunch  ", "Lunch"),
    ("Review\nthe PR", "Review the PR"),
    ("Review\r\n\n\nthe PR", "Review the PR"),
    ("\nLunch\n", "Lunch"),
    ("Walk\u{2028}the dog", "Walk the dog"),
    ("   \n\t  ", ""),
    ("", ""),
] as [(String, String)])
func `a saved note is one line, each run of line breaks a space, trimmed`(text: String, saved: String) {
    #expect(text.savedNote == saved)
}

@Test func `a saved note keeps the spaces and the characters inside it`() {
    #expect("Checkout, \"the redirect\"  again 😀".savedNote == "Checkout, \"the redirect\"  again 😀")
}

// MARK: - A break's note

@Test func `a break keeps its note as one line, cut to 200 characters with no space left at the end`() {
    #expect(BreakNote.limit == 200)
    #expect(BreakNote.checked("  Walk\nthe dog ") == "Walk the dog")
    #expect(BreakNote.checked(String(repeating: "a", count: 200)).count == 200)
    #expect(BreakNote.checked(String(repeating: "a", count: 201)) == String(repeating: "a", count: 200))
    // Cut inside the text, then trimmed, so a space at the cut is not kept.
    #expect(BreakNote.checked(String(repeating: "a", count: 199) + " and more") == String(repeating: "a", count: 199))
    #expect(BreakNote.checked(String(repeating: "😀", count: 250)).count == 200)
    #expect(BreakNote.checked(" \n ") == "")
}

// MARK: - His last notes

@Test func `a new note goes first, once, and at most three are kept`() {
    #expect(BreakNote.recentCount == 3)
    #expect(BreakNote.recent([], adding: "Lunch") == ["Lunch"])
    #expect(BreakNote.recent(["Lunch", "Walk"], adding: "Coffee") == ["Coffee", "Lunch", "Walk"])
    #expect(BreakNote.recent(["Coffee", "Lunch", "Walk"], adding: "Tea") == ["Tea", "Coffee", "Lunch"])
    #expect(BreakNote.recent(["Coffee", "Lunch", "Walk"], adding: "Walk") == ["Walk", "Coffee", "Lunch"])
    #expect(BreakNote.recent(["Coffee", "Lunch", "Walk"], adding: "Coffee") == ["Coffee", "Lunch", "Walk"])
}

@Test func `a blank note leaves his last notes as they are, and a new one is checked first`() {
    #expect(BreakNote.recent(["Lunch", "Walk"], adding: "") == ["Lunch", "Walk"])
    #expect(BreakNote.recent(["Lunch", "Walk"], adding: " \n ") == ["Lunch", "Walk"])
    #expect(BreakNote.recent(["Lunch", "Walk"], adding: "  Walk\n") == ["Walk", "Lunch"])
    #expect(BreakNote.recent([], adding: String(repeating: "b", count: 300)) == [String(repeating: "b", count: 200)])
}

@Test func `notes read back are checked, blanks and repeats left out, at most three in their order`() {
    #expect(BreakNote.recent(readBack: ["Lunch", "Walk"]) == ["Lunch", "Walk"])
    #expect(BreakNote.recent(readBack: [" Lunch ", "", "Walk\nfar", "Lunch", "  ", "Tea", "Coffee"])
        == ["Lunch", "Walk far", "Tea"])
    #expect(BreakNote.recent(readBack: [String(repeating: "c", count: 250)]) == [String(repeating: "c", count: 200)])
    #expect(BreakNote.recent(readBack: [String]()) == [])
}

@Test func `anything read back that is not a list of text gives no notes`() {
    #expect(BreakNote.recent(readBack: nil) == [])
    #expect(BreakNote.recent(readBack: "Lunch") == [])
    #expect(BreakNote.recent(readBack: 3) == [])
    #expect(BreakNote.recent(readBack: ["Lunch", 3] as [Any]) == [])
    #expect(BreakNote.recent(readBack: ["note": "Lunch"]) == [])
    #expect(BreakNote.recent(readBack: Data("Lunch".utf8)) == [])
}

// MARK: - Keys on "Break for"

@Test(arguments: zip(1 ... 4, TimerEngine.breakLengthChoices))
func `with the note field not focused, 1 to 4 start a break of that length at once`(key: Int, minutes: Int) {
    #expect(BreakLengthKey.digit(key).intent(isNoteFocused: false, isRepeat: false, preselected: 30)
        == .start(minutes: minutes))
}

@Test(arguments: [0, 5, 6, 7, 8, 9])
func `with the note field not focused, a number with no length on it passes on`(key: Int) {
    #expect(BreakLengthKey.digit(key).intent(isNoteFocused: false, isRepeat: false, preselected: 30) == .passOn)
}

@Test(arguments: TimerEngine.breakLengthChoices)
func `the Return key or the keypad's Enter starts the preselected length, focused or not`(preselected: Int) {
    for isNoteFocused in [false, true] {
        #expect(BreakLengthKey.return.intent(isNoteFocused: isNoteFocused, isRepeat: false, preselected: preselected)
            == .start(minutes: preselected))
    }
}

@Test func `the Escape key closes the panel, and with the note field focused it only leaves the field`() {
    #expect(BreakLengthKey.escape.intent(isNoteFocused: false, isRepeat: false, preselected: 5) == .closePanel)
    #expect(BreakLengthKey.escape.intent(isNoteFocused: true, isRepeat: false, preselected: 5) == .leaveNote)
}

@Test(arguments: 0 ... 9)
func `with the note field focused, every number types into it`(key: Int) {
    #expect(BreakLengthKey.digit(key).intent(isNoteFocused: true, isRepeat: false, preselected: 5) == .passOn)
    #expect(BreakLengthKey.digit(key).intent(isNoteFocused: true, isRepeat: true, preselected: 5) == .passOn)
}

@Test func `any other key passes on, focused or not, held or not, so Tab reaches the field and letters type`() {
    for isNoteFocused in [false, true] {
        for isRepeat in [false, true] {
            #expect(BreakLengthKey.other.intent(isNoteFocused: isNoteFocused, isRepeat: isRepeat, preselected: 5)
                == .passOn)
        }
    }
}

@Test func `a held key that acts does so once, its repeats do nothing and go no further`() {
    #expect(BreakLengthKey.digit(2).intent(isNoteFocused: false, isRepeat: true, preselected: 5) == .held)
    #expect(BreakLengthKey.return.intent(isNoteFocused: false, isRepeat: true, preselected: 5) == .held)
    #expect(BreakLengthKey.return.intent(isNoteFocused: true, isRepeat: true, preselected: 5) == .held)
    #expect(BreakLengthKey.escape.intent(isNoteFocused: false, isRepeat: true, preselected: 5) == .held)
    #expect(BreakLengthKey.escape.intent(isNoteFocused: true, isRepeat: true, preselected: 5) == .held)
    // A number with no length on it was never acting, so a held one still passes on.
    #expect(BreakLengthKey.digit(9).intent(isNoteFocused: false, isRepeat: true, preselected: 5) == .passOn)
}

/// Every key "Break for" tells apart, each number from 0 to 9 among them.
private let breakKeys: [BreakLengthKey] = (0 ... 9).map(BreakLengthKey.digit) + [.return, .escape, .other]

@Test(arguments: breakKeys)
func `while an input method composes in the field, every key goes to it, Return and Escape too`(key: BreakLengthKey) {
    for isNoteFocused in [false, true] {
        for isRepeat in [false, true] {
            #expect(key.intent(isNoteFocused: isNoteFocused, isComposing: true, isRepeat: isRepeat, preselected: 15)
                == .passOn)
        }
    }
}

@Test func `with no composing, the keys act as before`() {
    #expect(BreakLengthKey.return.intent(isNoteFocused: true, isComposing: false, isRepeat: false, preselected: 15)
        == .start(minutes: 15))
    #expect(BreakLengthKey.escape.intent(isNoteFocused: true, isComposing: false, isRepeat: false, preselected: 15)
        == .leaveNote)
    #expect(BreakLengthKey.digit(1).intent(isNoteFocused: false, isComposing: false, isRepeat: false, preselected: 15)
        == .start(minutes: 5))
}

// MARK: - Keys on the custom block form

@Test func `on the custom block form, Return starts, Escape goes back, and every other key passes on`() {
    #expect(CustomBlockKey.return.intent(isComposing: false, isRepeat: false) == .start)
    #expect(CustomBlockKey.escape.intent(isComposing: false, isRepeat: false) == .goBack)
    #expect(CustomBlockKey.other.intent(isComposing: false, isRepeat: false) == .passOn)
}

@Test func `on the custom block form, a held Return or Escape acts once, and a held letter still types`() {
    #expect(CustomBlockKey.return.intent(isComposing: false, isRepeat: true) == .held)
    #expect(CustomBlockKey.escape.intent(isComposing: false, isRepeat: true) == .held)
    #expect(CustomBlockKey.other.intent(isComposing: false, isRepeat: true) == .passOn)
}

@Test(arguments: [CustomBlockKey.return, .escape, .other])
func `on the custom block form, while an input method composes, every key goes to the field`(key: CustomBlockKey) {
    #expect(key.intent(isComposing: true, isRepeat: false) == .passOn)
    #expect(key.intent(isComposing: true, isRepeat: true) == .passOn)
}

@Test func `the lengths on the keys and the length read back are as they were before they moved`() {
    #expect(TimerEngine.breakLengthChoices.indices.map { TimerEngine.breakLength(onKey: $0 + 1) }
        == TimerEngine.breakLengthChoices)
    #expect(TimerEngine.breakLength(onKey: 0) == nil)
    #expect(TimerEngine.breakLength(onKey: TimerEngine.breakLengthChoices.count + 1) == nil)
    #expect(TimerEngine.breakLength(remembered: 30) == 30)
    #expect(TimerEngine.breakLength(remembered: 20) == TimerEngine.defaultBreakMinutes)
}

// MARK: - A break with nothing running

@Test func `a break with nothing running keeps its note checked, and keeps it once it ends`() throws {
    let resting = try #require(IdleBreak(start: nine, end: at(15), note: "  Walk\nthe dog "))
    #expect(resting.note == "Walk the dog")
    #expect(resting.ended(at: at(5))?.note == "Walk the dog")
    #expect(resting.ended(at: at(5))?.end == at(5))
    #expect(try #require(IdleBreak(start: nine, end: at(15))).note == "")
    let long = try #require(IdleBreak(start: nine, end: at(15), note: String(repeating: "w", count: 500)))
    #expect(long.note.count == BreakNote.limit)
    // A damaged span is refused whatever the note.
    #expect(IdleBreak(start: at(15), end: nine, note: "Walk") == nil)
}

@Test func `a break with nothing running started with a note keeps it through +15, and a new one replaces it`() throws {
    let desk = try Desk()
    var idleBreak: IdleBreak?

    try QuickAction.startBreak(minutes: 15, note: "Walk", with: desk.engine, idleBreak: &idleBreak, at: nine)
    #expect(idleBreak?.note == "Walk")
    #expect(idleBreak?.end == at(15))

    try QuickAction.extend.perform(with: desk.engine, idleBreak: &idleBreak, at: at(5))
    #expect(idleBreak?.note == "Walk")
    #expect(idleBreak?.end == at(30))
    #expect(try entries(desk.context).isEmpty)

    try QuickAction.breakOrEndBreak.perform(with: desk.engine, idleBreak: &idleBreak, at: at(10))
    #expect(idleBreak == nil)
    try QuickAction.startBreak(minutes: 5, with: desk.engine, idleBreak: &idleBreak, at: at(11))
    #expect(idleBreak?.note == "")
}

@Test func `a break started with a note while working gives the note to its break entry, never to the block`() throws {
    let desk = try Desk()
    var idleBreak: IdleBreak?
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)

    try QuickAction.startBreak(minutes: 15, note: " Coffee\n", with: desk.engine, idleBreak: &idleBreak, at: at(20))

    #expect(idleBreak == nil)
    let all = try entries(desk.context)
    #expect(all.map(\.kind) == [.work, .break])
    #expect(all.map(\.note) == ["Review the checkout PR", "Coffee"])
    #expect(try desk.engine.runningBlock()?.note == "Review the checkout PR")
}

@Test func `the panel of a break with nothing running shows its note, and a block's panel shows none`() throws {
    let desk = try Desk()
    let resting = try #require(IdleBreak(start: nine, end: at(15), note: "Walk"))
    #expect(CompactPanel(idleBreak: resting, at: at(1), tracked: 0).note == "Walk")
    let unnoted = try #require(IdleBreak(start: nine, end: at(15)))
    #expect(CompactPanel(idleBreak: unnoted, at: at(1), tracked: 0).note == "")

    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)
    let status = try desk.engine.settle(at: at(1))
    let block = try #require(try desk.engine.runningBlock())
    let panel = try #require(CompactPanel(status: status, block: block, tracked: 60))
    #expect(panel.note == "")
}
