@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Each command as a short phrase, so a test names what it expects in one string.
private func phrase(_ command: BarCommand) -> String {
    switch command {
    case let .start(workspace, minutes, issue):
        "start \(workspace.name)" + (minutes.map { " for \($0)" } ?? "") + phrase(issue)
    case .pause: "pause"
    case .resume: "resume"
    case let .takeBreak(minutes): "break" + (minutes.map { " \($0)" } ?? "")
    case .extend: "+15"
    case .end: "end"
    }
}

/// The issue a start names, as ` on ACM-412` or ` on task <title>`, or why
/// its key was refused.
private func phrase(_ issue: BarIssue?) -> String {
    switch issue {
    case let .key(key, _): " on \(key)"
    case let .refused(refusal): " refused \(refusal)"
    case let .task(task): " on task \(task.title)"
    case let .open(issue, _): " on \(issue.key)"
    case nil: ""
    }
}

/// What `text` reads as against the sample workspaces in Settings order:
/// Acme, Globex and Personal, then `more` after them.
private func read(_ text: String, more: [(name: String, archived: Bool)] = []) throws -> [String] {
    let desk = try Desk()
    let extra = more.enumerated().map { index, entry in
        let workspace = Workspace(name: entry.name, color: .teal, sortOrder: 3 + index)
        workspace.isArchived = entry.archived
        desk.context.insert(workspace)
        return workspace
    }
    return BarCommand.commands(for: text, in: [desk.acme, desk.globex, desk.personal] + extra).map(phrase)
}

// MARK: - Lengths

@Test(arguments: [
    ("90", 90), ("90m", 90), ("90min", 90), ("90M", 90), ("90MIN", 90),
    ("2h", 120), ("2H", 120), ("1h30", 90), ("1h30m", 90), ("1h30min", 90),
    ("1:30", 90), ("0:30", 30), ("25:00", 1500), ("1", 1),
])
func `a length reads as minutes, hours, both, or hours and minutes with a colon`(text: String, minutes: Int) {
    #expect(BarCommand.minutes(in: text) == minutes)
}

@Test(arguments: [
    "", "0", "00", "0h", "0m", "0:00", "0h0m", "h", "m", "min", "hm",
    "1:5", "1:75", "1:", ":30", "1 30", "90 min", "1h 30m",
    "-5", "1.5h", "90s", "2hm", "abc",
    // Digits from other scripts: Arabic-Indic, fullwidth and Devanagari.
    "٩٠", "９０", "९०",
])
func `text that names no length or a zero length reads as none`(text: String) {
    #expect(BarCommand.minutes(in: text) == nil)
}

@Test(arguments: [
    // Too large for an `Int` to parse at all.
    "99999999999999999999", "99999999999999999999h",
    // Fits as hours, but not once turned into minutes.
    "153722867280912931h",
    // The hours fit as minutes, and the minutes added on top do not.
    "153722867280912930h8",
])
func `a length too large for an Int reads as none and does not crash`(text: String) {
    #expect(BarCommand.minutes(in: text) == nil)
}

@Test(arguments: [
    ("ac 90", "start Acme for 90"), ("ac 90m", "start Acme for 90"), ("ac 90 min", "start Acme for 90"),
    ("ac 2h", "start Acme for 120"), ("AC 2H", "start Acme for 120"), ("ac 1h30", "start Acme for 90"),
    ("ac 1h30m", "start Acme for 90"), ("ac 1h 30m", "start Acme for 90"), ("ac 1:30", "start Acme for 90"),
    ("ac 0:30", "start Acme for 30"), ("ac 1h 30", "start Acme for 90"), ("ac 1h 30min", "start Acme for 90"),
    ("ac 90 m", "start Acme for 90"), ("AC 1H 30M", "start Acme for 90"), ("ac 24h", "start Acme for 1440"),
])
func `every form of a length works after a workspace's name`(text: String, expected: String) throws {
    #expect(try read(text) == [expected])
}

// MARK: - Workspaces

@Test(arguments: [
    ("ac 2h", ["start Acme for 120"]),
    ("pe 25", ["start Personal for 25"]),
    ("gl 45m", ["start Globex for 45"]),
    ("acme 1h", ["start Acme for 60"]),
    ("Acme", ["start Acme"]),
    ("a", ["start Acme"]),
    ("GLOBEX", ["start Globex"]),
    ("  ac   2h  ", ["start Acme for 120"]),
])
func `a workspace matches by the beginning of its name without regard to case`(
    text: String, expected: [String],
) throws {
    #expect(try read(text) == expected)
}

@Test(arguments: ["xyz", "xyz 2h", "acmex", "acme corp", "cme", "acme 1 30", "ac 2x"])
func `a name no workspace begins with gives nothing`(text: String) throws {
    #expect(try read(text).isEmpty)
}

@Test(arguments: [
    "ac 1 30", "ac 1 30m", "ac 2 30m", "ac 1h 1h", "ac 30m 1h", "ac 30m 30m", "ac 1:30 30", "ac 90 min 5",
])
func `two words that are not hours then minutes, or a number then its unit, are not one length`(text: String) throws {
    #expect(try read(text).isEmpty)
}

@Test func `a workspace whose name ends in a number keeps that number in its name`() throws {
    let copy = [(name: "Acme 2", archived: false)]
    #expect(try read("acme 2 1h", more: copy) == ["start Acme 2 for 60"])
    #expect(try read("acme 2 25", more: copy) == ["start Acme 2 for 25"])
    #expect(try read("acme 2 1h 30m", more: copy) == ["start Acme 2 for 90"])
    #expect(try read("acme 2", more: copy) == ["start Acme 2", "start Acme for 2"])
}

@Test func `the workspaces the whole text names come first, each group in Settings order`() throws {
    // "Acme 2" and "Acme 25" both begin with all of `acme 2`, and Acme only with `acme`.
    let copies = [(name: "Acme 2", archived: false), (name: "Acme 25", archived: false)]
    #expect(try read("acme 2", more: copies) == ["start Acme 2", "start Acme 25", "start Acme for 2"])
    #expect(try read("acme 2", more: copies.reversed()) == ["start Acme 25", "start Acme 2", "start Acme for 2"])
    #expect(try read("acme 25", more: copies) == ["start Acme 25", "start Acme for 25", "start Acme 2 for 25"])

    // Earlier in Settings order than Acme, and still first either way.
    let desk = try Desk()
    let copy = Workspace(name: "Acme 2", color: .teal, sortOrder: 0)
    desk.context.insert(copy)
    for order in [[copy, desk.acme], [desk.acme, copy]] {
        #expect(BarCommand.commands(for: "acme 2", in: order).map(phrase) == ["start Acme 2", "start Acme for 2"])
    }

    // A name that only matches with a length keeps its place among the other starts.
    #expect(try read("ac 2h", more: copies) == ["start Acme for 120", "start Acme 2 for 120", "start Acme 25 for 120"])
    #expect(try read("ac", more: copies) == ["start Acme", "start Acme 2", "start Acme 25"])
}

@Test func `the timer's commands still come before a workspace the whole text names`() throws {
    #expect(try read("p") == ["pause", "start Personal"])
    #expect(try read("p", more: [("P", false)]) == ["pause", "start Personal", "start P"])
    #expect(try read("e", more: [("E", false)]) == ["end", "start E"])
}

@Test func `an archived workspace never matches, even by its full name`() throws {
    let archived = [(name: "Acme 2", archived: true)]
    #expect(try read("acme 2", more: archived) == ["start Acme for 2"])
    #expect(try read("ac", more: archived) == ["start Acme"])
}

@Test func `an archived sample workspace is not offered`() throws {
    let desk = try Desk()
    desk.globex.isArchived = true
    let workspaces = [desk.acme, desk.globex, desk.personal]

    #expect(BarCommand.commands(for: "gl", in: workspaces).isEmpty)
    #expect(BarCommand.commands(for: "globex 2h", in: workspaces).isEmpty)
    #expect(BarCommand.commands(for: "ac", in: workspaces).map(phrase) == ["start Acme"])
}

@Test func `two workspaces that match both give a result, in Settings order`() throws {
    #expect(try read("ac", more: [("Acme 2", false)]) == ["start Acme", "start Acme 2"])
    #expect(try read("ac 2h", more: [("Acme 2", false)]) == ["start Acme for 120", "start Acme 2 for 120"])

    let desk = try Desk()
    let copy = Workspace(name: "Acme 2", color: .teal, sortOrder: 0)
    desk.context.insert(copy)
    #expect(BarCommand.commands(for: "ac", in: [copy, desk.acme]).map(phrase) == ["start Acme 2", "start Acme"])
}

@Test func `with no workspaces only the timer's commands are offered`() {
    #expect(BarCommand.commands(for: "ac 2h", in: []).isEmpty)
    #expect(BarCommand.commands(for: "p", in: []).map(phrase) == ["pause"])
}

// MARK: - The timer's commands

@Test(arguments: [
    ("p", ["pause", "start Personal"]),
    ("pa", ["pause"]),
    ("pause", ["pause"]),
    ("PAUSE", ["pause"]),
    ("pe", ["start Personal"]),
    ("r", ["resume"]),
    ("resume", ["resume"]),
    ("e", ["end"]),
    ("End", ["end"]),
    ("b", ["break"]),
    ("break", ["break"]),
    ("break 10", ["break 10"]),
    ("B 10", ["break 10"]),
    ("br 1h", ["break 60"]),
    ("break 1:30", ["break 90"]),
    ("break 1h 30m", ["break 90"]),
    ("break 1h 30", ["break 90"]),
    ("break 90 min", ["break 90"]),
    ("+", ["+15"]),
    ("+15", ["+15"]),
    ("+ 15", ["+15"]),
    ("+15m", ["+15"]),
])
func `a command matches by the beginning of its word, ahead of any workspace`(
    text: String, expected: [String],
) throws {
    #expect(try read(text) == expected)
}

@Test(arguments: [
    "paused", "ends", "end 5", "pause 5", "resume 5", "breaks", "break 0", "break x", "break 1 30",
    "break 2 1h", "break 1h 1h", "+30", "+0", "+x", "++15", "x",
])
func `a command with the wrong word or a length it does not take gives nothing`(text: String) throws {
    #expect(try read(text).isEmpty)
}

@Test(arguments: ["", " ", "   ", "\t", "\n", " \t "])
func `an empty field, or one of spaces only, gives nothing`(text: String) throws {
    #expect(try read(text).isEmpty)
}

// MARK: - Issue keys

/// What `text` reads as against the sample workspaces of `desk`, where
/// Acme's Web shop is tracked in Jira on ACM and Mobile app has no tracker.
private func readKeys(_ text: String, in desk: IssueDesk? = nil) throws -> [String] {
    let desk = try desk ?? IssueDesk()
    return BarCommand.commands(for: text, in: [desk.desk.acme, desk.desk.globex, desk.desk.personal]).map(phrase)
}

@Test(arguments: [
    ("ac 2h 412", "start Acme for 120 on ACM-412"), ("ac 2h ACM-412", "start Acme for 120 on ACM-412"),
    ("ac 2h acm-412", "start Acme for 120 on ACM-412"), ("AC 2H Acm-412", "start Acme for 120 on ACM-412"),
    ("acme 2h 412", "start Acme for 120 on ACM-412"), ("ac ACM-412", "start Acme on ACM-412"),
    ("ac 1h ACM-30", "start Acme for 60 on ACM-30"), ("ac 90 412", "start Acme for 90 on ACM-412"),
    ("ac 90m 412", "start Acme for 90 on ACM-412"), ("ac 1h30 412", "start Acme for 90 on ACM-412"),
    ("ac 1:30 412", "start Acme for 90 on ACM-412"), ("ac 1h 30m 412", "start Acme for 90 on ACM-412"),
    ("ac 90 min 412", "start Acme for 90 on ACM-412"), ("ac 25h ACM-1", "start Acme for 1500 on ACM-1"),
])
func `a key after the length, or alone after the name, starts on that issue in capitals`(
    text: String, expected: String,
) throws {
    #expect(try readKeys(text) == [expected])
}

@Test func `a key names the tracked Jira project whose scope is its prefix`() throws {
    let desk = try IssueDesk()
    let onWebShop = BarCommand.start(desk.desk.acme, minutes: 120, issue: .key("ACM-412", project: desk.webShop))
    #expect(BarCommand.commands(for: "ac 2h 412", in: [desk.desk.acme]) == [onWebShop])
    #expect(BarCommand.commands(for: "ac 2h acm-412", in: [desk.desk.acme]) == [onWebShop])
}

@Test(arguments: [
    ("ac 1h 30", "start Acme for 90"), ("ac 2h 59", "start Acme for 179"), ("ac 2h 0", "start Acme for 120"),
    ("ac 2h 60", "start Acme for 120 on ACM-60"), ("ac 2h 412", "start Acme for 120 on ACM-412"),
    // Globex has no tracked Jira project, and Personal only an untracked project.
    ("gl 2h 412", "start Globex for 532"), ("gl 2h 60", "start Globex for 180"), ("pe 1h 31", "start Personal for 91"),
])
func `after hours a number under 60 stays minutes, and 60 or more is the issue where Jira is tracked`(
    text: String, expected: String,
) throws {
    #expect(try readKeys(text) == [expected])
}

@Test func `a bare number with no length before it is the length, never a key`() throws {
    #expect(try readKeys("ac 412") == ["start Acme for 412"])
    #expect(try readKeys("acme 60") == ["start Acme for 60"])
}

@Test(arguments: [
    ("ac 2h ACMAPP-3", #"start Acme for 120 refused noProject(prefix: "ACMAPP")"#),
    ("ac ACMAPP-3", #"start Acme refused noProject(prefix: "ACMAPP")"#),
    ("gl 1h GLX-88", #"start Globex for 60 refused noProject(prefix: "GLX")"#),
    ("gl 90 412", "start Globex for 90 refused noJiraProject"),
    ("pe 90 412", "start Personal for 90 refused noJiraProject"),
])
func `a key that fits no project of the typed workspace is refused with its reason`(
    text: String, expected: String,
) throws {
    #expect(try readKeys(text) == [expected])
}

@Test(arguments: [
    "ac 2h #31", "ac #31", "ac 90 #31", "ACM-412", "412", "ac 2h ACM412", "ac 2h -412", "ac 2h ACM-412x",
    "ac ACM-412 2h", "ac 2h 412 30m", "ac 2h ACM-412 ACM-413", "ac 2h ٤١٢", "ac 2h ４１２",
])
func `a Trello key such as #31, a key that is not last, and other words are not read as keys`(text: String) throws {
    #expect(try readKeys(text).isEmpty)
}

@Test func `a key longer than a report's key may be is not read`() throws {
    let digits = String(repeating: "1", count: IssueReport.maximumKeyLength - "ACM-".count)
    #expect(try readKeys("ac 2h ACM-\(digits)") == ["start Acme for 120 on ACM-\(digits)"])
    #expect(try readKeys("ac 90 \(digits)") == ["start Acme for 90 on ACM-\(digits)"])
    #expect(try readKeys("ac 2h ACM-\(digits)1").isEmpty)
    #expect(try readKeys("ac 90 \(digits)1").isEmpty)
}

@Test func `a scope matches the key's prefix without regard to case`() throws {
    let desk = try IssueDesk()
    desk.webShop.trackerScope = "acm"
    #expect(try readKeys("ac 2h ACM-412", in: desk) == ["start Acme for 120 on ACM-412"])
    #expect(try readKeys("ac 2h 412", in: desk) == ["start Acme for 120 on ACM-412"])
}

@Test func `an untracked or archived Jira project counts as none`() throws {
    for change in [{ (project: Project) in project.isTimeTracked = false }, { $0.isArchived = true }] {
        let desk = try IssueDesk()
        change(desk.webShop)
        #expect(try readKeys("ac 2h ACM-412", in: desk).isEmpty)
        #expect(try readKeys("ac 2h 412", in: desk) == ["start Acme for 532"])
    }
}

@Test(arguments: [
    ("gl 1h GLX-88", []), ("ac 2h ACM-412", []), ("ac ACM-412", []), ("ac 90 412", []), ("pe 2h #31", []),
    ("ac 2h 412", ["start Acme for 532"]), ("ac 1h 30", ["start Acme for 90"]), ("ac 412", ["start Acme for 412"]),
])
func `with no tracked Jira project in any workspace, keys are not read and the bar reads as before`(
    text: String, expected: [String],
) throws {
    // A Trello project is no Jira project.
    let desk = try Desk()
    let trello = TrackerAccount(
        kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Personal Trello",
    )
    let sideProject = Project(name: "Side project", workspace: desk.personal)
    sideProject.trackerAccount = trello
    sideProject.trackerScope = "5a0000000000000000000b01"
    desk.context.insert(trello)
    desk.context.insert(sideProject)
    try desk.context.save()
    #expect(BarCommand.commands(for: text, in: [desk.acme, desk.globex, desk.personal]).map(phrase) == expected)
}

@Test func `a Jira project of an archived workspace does not make keys read`() throws {
    let desk = try IssueDesk()
    desk.desk.acme.isArchived = true
    #expect(try readKeys("gl 1h GLX-88", in: desk).isEmpty)
    #expect(try readKeys("gl 2h 412", in: desk) == ["start Globex for 532"])
}

@Test func `with two Jira projects a whole key picks by its scope, and a number or a shared scope is refused`() throws {
    let desk = try IssueDesk()
    desk.mobileApp.trackerAccount = desk.jira
    desk.mobileApp.trackerScope = "ACMAPP"
    let acme = desk.desk.acme
    #expect(try readKeys("ac 2h 412", in: desk) == ["start Acme for 120 refused severalJiraProjects"])
    #expect(BarCommand.commands(for: "ac 2h ACMAPP-3", in: [acme])
        == [.start(acme, minutes: 120, issue: .key("ACMAPP-3", project: desk.mobileApp))])
    #expect(BarCommand.commands(for: "ac 2h ACM-412", in: [acme])
        == [.start(acme, minutes: 120, issue: .key("ACM-412", project: desk.webShop))])

    desk.mobileApp.trackerScope = "acm"
    #expect(try readKeys("ac 2h ACM-412", in: desk) == [#"start Acme for 120 refused severalProjects(prefix: "ACM")"#])
}

@Test(arguments: [nil, "", "  "] as [String?])
func `a number for a Jira project with no scope is refused, and a whole key finds no project`(scope: String?) throws {
    let desk = try IssueDesk()
    desk.webShop.trackerScope = scope
    #expect(try readKeys("ac 2h 412", in: desk) == [#"start Acme for 120 refused noScope(project: "Web shop")"#])
    #expect(try readKeys("ac 2h ACM-412", in: desk) == [#"start Acme for 120 refused noProject(prefix: "ACM")"#])
}

@Test func `a workspace whose name ends in a number keeps it while another workspace has a Jira project`() throws {
    let desk = try IssueDesk()
    let copy = Workspace(name: "Acme 2", color: .teal, sortOrder: 3)
    desk.context.insert(copy)
    // The longest name comes first, before Settings order, so either order reads the same.
    for workspaces in [[desk.desk.acme, copy], [copy, desk.desk.acme]] {
        func read(_ text: String) -> [String] {
            BarCommand.commands(for: text, in: workspaces).map(phrase)
        }
        #expect(read("acme 2") == ["start Acme 2", "start Acme for 2"])
        #expect(read("acme 2 25") == ["start Acme 2 for 25", "start Acme for 2 on ACM-25"])
        #expect(read("acme 2 90") == ["start Acme 2 for 90", "start Acme for 2 on ACM-90"])
        #expect(read("acme 2 ACM-412")
            == [#"start Acme 2 refused noProject(prefix: "ACM")"#, "start Acme for 2 on ACM-412"])
        #expect(read("acme 2 1h") == ["start Acme 2 for 60"])
        #expect(read("acme 2 1h 30") == ["start Acme 2 for 90"])
        #expect(read("acme 2 2h 412") == ["start Acme 2 for 532"])
        // A name both begin with: each workspace reads its own way, and a key comes before a length.
        #expect(read("acme 2h 412") == ["start Acme for 120 on ACM-412", "start Acme 2 for 532"])
    }
}
