@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #186: the panel never grows taller than the screen. The lists have the
// panel's own sizes: the four answers about time away in rows 44 pt tall and
// 8 pt apart, three workspaces in rows 56 pt tall and 8 pt apart, and six
// rows of "Today" 46 pt tall with no room between them, under 300 pt of
// everything else. With room for everything the panel is 914 pt tall.

private let answers = PanelFit.Rows(count: 4, height: 44, spacing: 8, drawn: 200)
private let workspaces = PanelFit.Rows(count: 3, height: 56, spacing: 8, drawn: 184)
private let today = PanelFit.Rows(count: 6, height: 46, spacing: 0, drawn: 230)
private let rest = 300.0
private let natural = rest + 200 + 184 + 230

/// The steps for the panel above in `room`, drawn with no step taken.
private func fit(room: Double, pinned: Double? = nil) -> PanelFit {
    PanelFit(
        room: room, height: natural, answers: answers, workspaces: workspaces, today: today, moreHeight: 46,
        pinned: pinned,
    )
}

/// The steps a panel takes as `fit` says, as `paired answers, paired
/// workspaces, today rows`, such as `answers workspaces today 3`, or `none`.
private func steps(_ fit: PanelFit) -> String {
    let taken = [
        fit.pairsAnswers ? "answers" : nil, fit.pairsWorkspaces ? "workspaces" : nil,
        fit.todayRows.map { "today \($0)" },
    ].compactMap(\.self).joined(separator: " ")
    return taken.isEmpty ? "none" : taken
}

// MARK: - The cap

@Test func `the cap is the screen's visible height, or the smaller stand-in, less 12 points`() {
    #expect(PanelFit.margin == 12)
    #expect(PanelFit.cap(visibleHeight: 896) == 884)
    #expect(PanelFit.cap(visibleHeight: 896, standIn: nil) == 884)
    #expect(PanelFit.cap(visibleHeight: 896, standIn: 600) == 588)
    #expect(PanelFit.cap(visibleHeight: 896, standIn: 700) == 688)
    #expect(PanelFit.cap(visibleHeight: 896, standIn: 896) == 884)
    // A stand-in taller than the screen does not count.
    #expect(PanelFit.cap(visibleHeight: 896, standIn: 900) == 884)
    #expect(PanelFit.cap(visibleHeight: 896, standIn: 9999) == 884)
}

// MARK: - The steps, in order

@Test func `with room for everything, or exactly that, the panel takes no step and nothing scrolls its top`() {
    #expect(PanelFit() == PanelFit(
        room: 0, height: 0, answers: nil, workspaces: nil, today: nil, moreHeight: 46,
    ))
    #expect(steps(PanelFit()) == "none")
    #expect(!PanelFit().scrollsTop)
    for room in [natural, natural + 1, 10000] {
        #expect(fit(room: room) == PanelFit())
    }
}

@Test(arguments: [
    // One point over: the answers sit two by two, which saves 104 points.
    (natural - 1, "answers"),
    (natural - 104, "answers"),
    // Then the workspaces, which saves 64 more.
    (natural - 105, "answers workspaces"),
    (natural - 168, "answers workspaces"),
    // Then "Today": 3 rows and "+3 more" save 46, 2 rows and "+4 more" save 92.
    (natural - 169, "answers workspaces today 3"),
    (natural - 168 - 46, "answers workspaces today 3"),
    (natural - 168 - 47, "answers workspaces today 2"),
    (natural - 168 - 92, "answers workspaces today 2"),
    // Never fewer than 2, however little room there is.
    (natural - 168 - 93, "answers workspaces today 2"),
    (100, "answers workspaces today 2"),
    (0, "answers workspaces today 2"),
] as [(Double, String)])
func `the panel takes its steps in order, each only while it would still pass the cap`(room: Double, taken: String) {
    #expect(steps(fit(room: room)) == taken)
}

@Test func `a step that saves nothing is skipped and the next one is taken`() {
    let one = PanelFit.Rows(count: 1, height: 44, spacing: 8, drawn: 44)
    let lone = PanelFit(room: 100, height: 400, answers: one, workspaces: one, today: nil, moreHeight: 46)

    #expect(!lone.pairsAnswers)
    #expect(!lone.pairsWorkspaces)

    // One answer one per row: the panel is 758 pt tall with room for everything.
    let skipped = PanelFit(
        room: 757, height: natural - 200 + 44, answers: one, workspaces: workspaces, today: today,
        moreHeight: 46,
    )
    #expect(steps(skipped) == "workspaces")
}

@Test func `the compact panel, with no workspaces or Today to shorten, pairs only the answers and then scrolls`() {
    let compact = PanelFit(
        room: 300, height: 900, answers: answers, workspaces: nil, today: nil, moreHeight: 46,
    )
    #expect(steps(compact) == "answers")

    let noQuestion = PanelFit(room: 300, height: 900, answers: nil, workspaces: nil, today: nil, moreHeight: 46)
    #expect(noQuestion == PanelFit())
}

@Test(arguments: [
    // With up to 5 rows shown, "+N more" in place of the fifth saves nothing.
    (PanelFit.Rows(count: 3, height: 46, spacing: 0, drawn: 138), nil),
    (PanelFit.Rows(count: 2, height: 46, spacing: 0, drawn: 92), nil),
    (PanelFit.Rows(count: 1, height: 46, spacing: 0, drawn: 46), nil),
    (PanelFit.Rows(count: 0, height: 46, spacing: 0, drawn: 0), nil),
    // From 4 rows on, 2 rows and "+N more" save something.
    (PanelFit.Rows(count: 4, height: 46, spacing: 0, drawn: 184), 2),
    // A longer list counts as its first 5 rows.
    (PanelFit.Rows(count: 40, height: 46, spacing: 0, drawn: 230), 2),
] as [(PanelFit.Rows, Int?)])
func `the panel's Today keeps at least 2 rows, and shows them all while fewer rows would save nothing`(
    list: PanelFit.Rows, rows: Int?,
) {
    let tight = PanelFit(room: 0, height: 500, answers: nil, workspaces: nil, today: list, moreHeight: 46)
    #expect(tight.todayRows == rows)
    #expect(PanelFit.todayLimit == 5)
    #expect(PanelFit.todayMinimum == 2)
}

@Test func `the panel's Today counts the room between its rows and above the more row`() {
    let spaced = PanelFit.Rows(count: 6, height: 40, spacing: 6, drawn: 5 * 40 + 4 * 6)
    // 4 rows and "+2 more" save nothing: one row and its room, 46, for the
    // more row, 40, and the room above it, 6. 3 rows save 46, 2 rows 92.
    #expect(PanelFit(room: 499, height: 500, answers: nil, workspaces: nil, today: spaced, moreHeight: 40)
        .todayRows == 3)
    #expect(PanelFit(room: 500 - 46, height: 500, answers: nil, workspaces: nil, today: spaced, moreHeight: 40)
        .todayRows == 3)
    #expect(PanelFit(room: 500 - 47, height: 500, answers: nil, workspaces: nil, today: spaced, moreHeight: 40)
        .todayRows == 2)
}

// MARK: - A step never undoes itself

@Test func `measured again as drawn after its steps, the panel keeps the same steps at every room`() {
    for room in stride(from: 0.0, through: natural + 20, by: 1) {
        let first = fit(room: room, pinned: 450)
        let drawnAnswers = first.pairsAnswers ? answers.height(ofRows: 2) : answers.drawn
        let drawnWorkspaces = first.pairsWorkspaces ? workspaces.height(ofRows: 2) : workspaces.drawn
        let drawnToday = first.todayRows.map { today.height(ofRows: $0) + 46 } ?? today.drawn
        let height = rest + drawnAnswers + drawnWorkspaces + drawnToday
        let again = PanelFit(
            room: room, height: height,
            answers: PanelFit.Rows(count: 4, height: 44, spacing: 8, drawn: drawnAnswers),
            workspaces: PanelFit.Rows(count: 3, height: 56, spacing: 8, drawn: drawnWorkspaces),
            today: PanelFit.Rows(count: 6, height: 46, spacing: 0, drawn: drawnToday), moreHeight: 46,
            pinned: 450 - answers.drawn + drawnAnswers,
        )
        #expect(again == first, "at \(room) pt")
    }
}

// MARK: - The top scrolls with the rest

@Test func `the top scrolls only while the parts that stay in place pass the room on their own`() {
    let alone = { (pinned: Double?, room: Double) in
        PanelFit(room: room, height: 900, answers: nil, workspaces: nil, today: nil, moreHeight: 46, pinned: pinned)
    }
    #expect(!alone(nil, 0).scrollsTop)
    #expect(!alone(588, 588).scrollsTop)
    #expect(alone(589, 588).scrollsTop)
    #expect(!alone(0, 0).scrollsTop)
}

@Test func `the top scrolls from its height with the answers as the steps draw them, two by two or not`() {
    // The pinned part holds the answers one per row, 200 pt, and the steps
    // pair them, 96 pt, so it needs 104 pt less than it is drawn now.
    #expect(!fit(room: 500, pinned: 600).scrollsTop)
    #expect(!fit(room: 496, pinned: 600).scrollsTop)
    #expect(fit(room: 495, pinned: 600).scrollsTop)
    // Drawn two by two already, the same.
    let paired = PanelFit.Rows(count: 4, height: 44, spacing: 8, drawn: 96)
    let drawnPaired = { (room: Double) in
        PanelFit(
            room: room, height: natural - 104, answers: paired, workspaces: workspaces, today: today,
            moreHeight: 46, pinned: 496,
        )
    }
    #expect(!drawnPaired(496).scrollsTop)
    #expect(drawnPaired(495).scrollsTop)
    // With room for everything the answers stay one per row, and count so.
    #expect(!fit(room: natural, pinned: natural).scrollsTop)
    #expect(fit(room: natural, pinned: natural + 1).scrollsTop)
}

// MARK: - The stand-in for a smaller screen

@Test(arguments: [("400", 400), ("600", 600), ("700", 700), ("900", 900), ("9999", 9999), ("000600", 600)]
    as [(String, Double)])
func `the panel height argument reads ASCII digits from 400 to 9999`(raw: String, height: Double) {
    #expect(PanelHeightStandIn.height(from: raw) == height)
}

@Test(arguments: [
    "399", "0", "10000", "999999", "", "-600", "+600", " 600", "600 ", "600\n", "600pt", "600.0", "6e2", "0x258",
    "\u{666}\u{660}\u{660}", "\u{FF16}\u{FF10}\u{FF10}", "0000600", String(repeating: "6", count: 100_000),
])
func `the panel height argument rejects anything else`(raw: String) {
    #expect(PanelHeightStandIn.height(from: raw) == nil)
}

@Test func `a whole number is one to six ASCII digits within the range, its ends included`() {
    #expect(wholeNumber(from: "5", in: 5 ... 5) == 5)
    #expect(wholeNumber(from: "4", in: 5 ... 5) == nil)
    #expect(wholeNumber(from: "6", in: 5 ... 5) == nil)
    #expect(wholeNumber(from: "000000", in: 0 ... 10) == 0)
    #expect(wholeNumber(from: "999999", in: 0 ... Int.max) == 999_999)
    #expect(wholeNumber(from: "1000000", in: 0 ... Int.max) == nil)
    #expect(wholeNumber(from: "", in: 0 ... Int.max) == nil)
    #expect(wholeNumber(from: "-1", in: -5 ... 5) == nil)
}

// MARK: - More sample workspaces

@Test(arguments: [("3", 3), ("9", 9), ("12", 12), ("03", 3), ("000012", 12)] as [(String, Int)])
func `the sample workspaces argument reads a count from 3 to 12`(raw: String, count: Int) {
    #expect(SampleWorkspaces.count(from: raw) == count)
}

@Test(arguments: [
    "2", "0", "13", "99", "", "-9", "+9", "9 ", " 9", "nine", "9.0", "\u{669}", "\u{FF19}", "0000009",
    String(repeating: "9", count: 100_000),
])
func `the sample workspaces argument rejects anything else`(raw: String) {
    #expect(SampleWorkspaces.count(from: raw) == nil)
}

/// The sample workspaces after `SampleWorkspaces.seed(upTo: count)`, by sort order.
private func seededWorkspaces(upTo count: Int) throws -> [Workspace] {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: nine)
    try SampleWorkspaces.seed(upTo: count, into: context)
    return try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
}

@Test func `nine sample workspaces follow Acme, Globex and Personal in order, in the colors in turn`() throws {
    let nine = try seededWorkspaces(upTo: 9)
    let colors = WorkspaceColor.allCases

    #expect(nine.map(\.name) == [
        "Acme", "Globex", "Personal", "Errands", "Garden", "Music", "Writing", "Cooking", "Travel",
    ])
    #expect(nine.map(\.sortOrder) == Array(0 ..< 9))
    #expect(nine.dropFirst(3).map(\.color) == (3 ..< 9).map { colors[$0 % colors.count] })
    #expect(nine.dropFirst(3).allSatisfy { $0.projects ?? [] == [] && $0.defaultBlockMinutes == 60 })
}

@Test(arguments: [(12, 12), (100, 12), (3, 3), (0, 3), (-5, 3)] as [(Int, Int)])
func `the sample workspaces stop at twelve, and three or fewer adds none`(count: Int, total: Int) throws {
    let seeded = try seededWorkspaces(upTo: count)
    #expect(seeded.count == total)
    #expect(Array(seeded.prefix(3).map(\.name)) == ["Acme", "Globex", "Personal"])
    if total == 12 {
        #expect(seeded.last?.name == "Home")
    }
}

// MARK: - Today does not repeat the plan line

/// A desk with Acme's block planned from 11:30, a lunch break at 12:30 and
/// Globex's block at 15:00 on Monday, around Acme weekly and Globex sync.
private func plannedDesk() throws -> Desk {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11, 30), 60)
    try desk.addBreak(monday(12, 30), 30)
    try desk.add(desk.globex, monday(15), 30)
    return desk
}

/// The plan and the rows of "Today" on `desk` at `now`.
private func todayOn(_ desk: Desk, at now: Date) throws -> (plan: DuePlan, rows: [DayTimeline.Row]) {
    let plan = try DuePlan(dayOff(desk, at: now), in: desk.context, calendar: prague)
    let timeline = try DayTimeline(
        day: now, entries: [], meetings: mondayMeetings, choices: bothCounted, in: desk.context, now: now,
        calendar: prague,
    )
    return (plan, timeline.rows(ahead: now, planned: plan.ahead, breaks: plan.breaksAhead))
}

/// A row of "Today" as `planned Acme 11:30+60`, `planned break 30` or `meeting Globex sync`.
private func todayLine(_ row: DayTimeline.Row) -> String {
    switch row {
    case let .planned(block): "planned \(blockLine(block))"
    case let .plannedBreak(plannedBreak): "planned break \(plannedBreak.plannedMinutes)"
    case let .item(item):
        if case let .meeting(meeting) = item.kind {
            "meeting \(meeting.title)"
        } else {
            "item"
        }
    }
}

@Test func `with nothing running Today leaves out the due block the plan line offers, and only that row`() throws {
    let (plan, rows) = try todayOn(plannedDesk(), at: monday(11, 40))
    let offer = try #require(plan.panelOffer(isRunning: false, hasWorkspaces: true))

    #expect(rows.map(todayLine) == [
        "planned Acme 11:30+60", "planned break 30", "meeting Globex sync", "planned Globex 15:00+30",
    ])
    #expect(offer.id == rows.first?.plannedItem?.id)
    #expect(plan.panelToday(rows, isRunning: false, hasWorkspaces: true).map(todayLine) == [
        "planned break 30", "meeting Globex sync", "planned Globex 15:00+30",
    ])
}

@Test func `while a block runs, or with no workspace, there is no plan line, and Today keeps every row`() throws {
    let (plan, rows) = try todayOn(plannedDesk(), at: monday(11, 40))

    #expect(plan.panelToday(rows, isRunning: true, hasWorkspaces: true).map(\.id) == rows.map(\.id))
    #expect(plan.panelToday(rows, isRunning: false, hasWorkspaces: false).map(\.id) == rows.map(\.id))
}

@Test func `a planned break the plan line offers shows once too`() throws {
    let (plan, rows) = try todayOn(plannedDesk(), at: monday(12, 35))

    // Acme's block ended at 12:30, and the lunch break from 12:30 is due.
    #expect(rows.map(todayLine) == ["planned break 30", "meeting Globex sync", "planned Globex 15:00+30"])
    #expect(plan.panelOffer(isRunning: false, hasWorkspaces: true) == .plannedBreak(plan.breaksAhead[0]))
    #expect(plan.panelToday(rows, isRunning: false, hasWorkspaces: true).map(todayLine) == [
        "meeting Globex sync", "planned Globex 15:00+30",
    ])
}

@Test func `before anything is due, Today leaves out the next block the plan line offers`() throws {
    let (plan, rows) = try todayOn(plannedDesk(), at: monday(9))

    #expect(plan.panelToday(rows, isRunning: false, hasWorkspaces: true).map(todayLine) == [
        "meeting Acme weekly", "planned break 30", "meeting Globex sync", "planned Globex 15:00+30",
    ])
}

@Test func `with no plan Today keeps every row`() throws {
    let (plan, rows) = try todayOn(Desk(), at: monday(9))

    #expect(rows.map(todayLine) == ["meeting Acme weekly", "meeting Globex sync"])
    #expect(plan.panelToday(rows, isRunning: false, hasWorkspaces: true).map(\.id) == rows.map(\.id))
}

@Test func `a row's planned item is its block or its break, and none for a meeting`() throws {
    let (plan, rows) = try todayOn(plannedDesk(), at: monday(11, 40))
    let items = rows.map(\.plannedItem)

    #expect(items[2] == nil)
    #expect(items[0] == .block(plan.ahead[0]))
    #expect(items[1] == .plannedBreak(plan.breaksAhead[0]))
    #expect(items[3] == .block(plan.ahead[1]))
}
