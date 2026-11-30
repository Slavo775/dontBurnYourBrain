@testable import DontBurnCore
import Foundation
import Testing

/// A desk with `count` working Acme sessions, "s1" to "s<count>", listed in that order.
private func desk(working count: Int) throws -> SessionDesk {
    var desk = SessionDesk()
    for number in stride(from: 1, through: count, by: 1) {
        try desk.add("s\(number)", .working, at: TimeInterval(number))
    }
    return desk
}

// MARK: - The rows in list order

@Test func `the rows are the sections' rows in list order, each with the group it is listed in`() throws {
    var desk = SessionDesk()
    try desk.add("idle", .idle, at: 0)
    try desk.add("working", .working, at: 1)
    try desk.add("waiting", .needsYou, at: 2)
    let list = desk.list(at: 60)

    #expect(list.rows.map(\.id) == ["waiting", "working", "idle"])
    #expect(list.rows.map(\.group) == [.needsYou, .working, .idle])
    for section in list.sections {
        #expect(section.rows.allSatisfy { $0.group == section.group }, "\(section.group)")
    }
}

@Test func `an empty list has no rows`() {
    #expect(SessionDesk().list(at: 0).rows.isEmpty)
}

// MARK: - ⌘1 to ⌘9

@Test func `nine rows are reached from the keyboard`() {
    #expect(SessionList.keyedRowCount == 9)
}

@Test func `the first nine rows are numbered 1 to 9 in list order, and the rest have no number`() throws {
    let list = try desk(working: 11).list(at: 60)

    #expect(list.rows.map { list.key(of: $0.id) } == [1, 2, 3, 4, 5, 6, 7, 8, 9, nil, nil])
    #expect(list.key(of: "nobody") == nil)
    #expect(list.key(of: "") == nil)
}

@Test func `a row without Focus has its number, but its key focuses nothing`() throws {
    var desk = SessionDesk()
    try desk.add("waiting-no-focus", .needsYou, at: 0, canFocus: false)
    try desk.add("working", .working, at: 1)
    let list = desk.list(at: 60)

    #expect(list.key(of: "waiting-no-focus") == 1)
    #expect(list.key(of: "working") == 2)
    #expect(list.focusableRow(onKey: 1) == nil)
    #expect(list.focusableRow(onKey: 2)?.id == "working")
}

@Test func `each key from 1 to 9 focuses the row at its place`() throws {
    let list = try desk(working: 11).list(at: 60)

    for key in 1 ... 9 {
        #expect(list.focusableRow(onKey: key)?.id == "s\(key)")
    }
}

@Test(arguments: [Int.min, -1, 0, 10, 11, 99, Int.max])
func `a key outside 1 to 9 focuses nothing, though a row is there`(key: Int) throws {
    #expect(try desk(working: 11).list(at: 60).focusableRow(onKey: key) == nil)
}

@Test(arguments: [4, 5, 9])
func `a key past the last row focuses nothing`(key: Int) throws {
    #expect(try desk(working: 3).list(at: 60).focusableRow(onKey: key) == nil)
}

@Test func `with no session no key focuses anything`() {
    let list = SessionDesk().list(at: 0)

    #expect((1 ... 9).allSatisfy { list.focusableRow(onKey: $0) == nil })
}

@Test func `a terminal whose Automation was denied keeps its rows' numbers, but their keys focus nothing`() throws {
    let list = try desk(working: 2).list(at: 60, automationDenied: [.iTerm2])

    #expect(list.key(of: "s1") == 1)
    #expect(list.focusableRow(onKey: 1) == nil)
    #expect(list.focusableRow(onKey: 2) == nil)
}

@Test func `the keys follow the chosen chip, and a row it hides has no number`() throws {
    var desk = SessionDesk()
    try desk.add("web", .needsYou, at: 0)
    try desk.add("data", .working, at: 1, in: "/code/globex-data")
    try desk.add("reading", .idle, at: 2, in: "/code/reading-notes")
    try desk.add("scratch", .idle, at: 3, in: "/code/scratch")
    let all = desk.list(at: 60)
    let globex = desk.list(at: 60, filter: .workspace(desk.globex.id))
    let other = desk.list(at: 60, filter: .other)

    #expect(all.focusableRow(onKey: 1)?.id == "web")
    #expect(all.focusableRow(onKey: 4)?.id == "reading")
    #expect(globex.rows.map(\.id) == ["data"])
    #expect(globex.focusableRow(onKey: 1)?.id == "data")
    #expect(globex.focusableRow(onKey: 2) == nil)
    #expect(globex.key(of: "web") == nil)
    #expect(other.focusableRow(onKey: 1)?.id == "scratch")
    #expect(other.key(of: "scratch") == 1)
}
