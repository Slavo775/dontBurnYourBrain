@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212: Report mode's CSV file, one row per interval per day, read on
// Friday 20 November 2026 in Prague.

private let header = "\u{FEFF}day,start,end,workspace,project,reference,task,note,minutes,source\r\n"

private func csv(_ report: OwnTaskReport) -> String {
    report.csv(timeZone: prague.timeZone)
}

/// A desk with Data platform's "Retry the nightly import" (GLX-101) and Web shop's "Fix the footer".
private struct TwoTasks {
    let desk: TaskDesk
    let retry: OwnTask
    let footer: OwnTask

    init() throws {
        desk = try TaskDesk()
        retry = try desk.task("Retry the nightly import", reference: "GLX-101", in: desk.dataPlatform)
        footer = try desk.task("Fix the footer", in: desk.webShop)
    }
}

@Test func `the file has one byte-order mark, the columns in order, a row per interval and CRLF after each`() throws {
    let tasks = try TwoTasks()
    let (desk, retry, footer) = (tasks.desk, tasks.retry, tasks.footer)
    try desk.entry(on: footer, local(11, 16, 10), local(11, 16, 11))
    try desk.entry(on: retry, local(11, 17, 9), local(11, 17, 10, 30), note: "Daily")
    try desk.accept(45, on: retry, day: local(11, 17), from: local(11, 17, 11))
    try desk.entry(on: retry, local(11, 18, 13), local(11, 18, 14, 15), source: .manual)
    try desk.entry(on: retry, local(11, 19, 10), local(11, 19, 10, 30), source: .calendar)

    let text = try csv(desk.report(reportWeek()))

    #expect(OwnTaskReport.columns == [
        "day", "start", "end", "workspace", "project", "reference", "task", "note", "minutes", "source",
    ])
    #expect(Array(text.utf8.prefix(3)) == [0xEF, 0xBB, 0xBF])
    #expect(text == header
        + "2026-11-16,2026-11-16T10:00:00+01:00,2026-11-16T11:00:00+01:00,Acme,Web shop,,Fix the footer,,60,timer\r\n"
        + "2026-11-17,2026-11-17T09:00:00+01:00,2026-11-17T10:30:00+01:00,Globex,Data platform,GLX-101,"
        + "Retry the nightly import,Daily,90,timer\r\n"
        + "2026-11-17,2026-11-17T11:00:00+01:00,,Globex,Data platform,GLX-101,Retry the nightly import,,45,AI\r\n"
        + "2026-11-18,2026-11-18T13:00:00+01:00,2026-11-18T14:15:00+01:00,Globex,Data platform,GLX-101,"
        + "Retry the nightly import,,75,by hand\r\n"
        + "2026-11-19,2026-11-19T10:00:00+01:00,2026-11-19T10:30:00+01:00,Globex,Data platform,GLX-101,"
        + "Retry the nightly import,,30,calendar\r\n")
}

@Test func `a report with no rows writes the header alone`() throws {
    let desk = try TwoTasks().desk

    #expect(try csv(desk.report(reportWeek())) == header)
}

@Test func `the minutes column adds up to the report's total, AI time included`() throws {
    let tasks = try TwoTasks()
    let (desk, retry, footer) = (tasks.desk, tasks.retry, tasks.footer)
    try desk.entry(on: footer, local(11, 15, 23, 10), local(11, 16, 0, 50, second: 40))
    try desk.entry(on: retry, local(11, 17, 23, 30), local(11, 18, 0, 45))
    try desk.entry(on: retry, local(11, 18, 9, 0, second: 30), local(11, 18, 10))
    try desk.accept(45, on: retry, day: local(11, 19), from: local(11, 19, 9))
    let report = try desk.report(reportWeek())

    let read = csvRecords(csv(report)).dropFirst()

    // 50 on Monday, 30 and 45 across midnight, 59 rounded down, 45 AI.
    #expect(read.map { $0[8] } == ["50", "30", "45", "59", "45"])
    #expect(read.reduce(0) { $0 + (Int($1[8]) ?? 0) } == Int(report.total.total / 60))
    #expect(minutes(report.total) == [184, 45, 229])
}

@Test func `an entry across midnight is a row per day, each cut at midnight and at the period's edges`() throws {
    let tasks = try TwoTasks()
    let (desk, footer) = (tasks.desk, tasks.footer)
    try desk.entry(on: footer, local(11, 17, 23, 30), local(11, 18, 0, 45))
    try desk.entry(on: footer, local(11, 15, 23), local(11, 16, 1))
    let wednesday = ReportPeriod(from: local(11, 18), through: local(11, 18), calendar: prague)
    let rest = ",Acme,Web shop,,Fix the footer,,"

    let week = try csv(desk.report(reportWeek()))
    let oneDay = try csv(desk.report(wednesday))

    #expect(week == header
        + "2026-11-16,2026-11-16T00:00:00+01:00,2026-11-16T01:00:00+01:00" + rest + "60,timer\r\n"
        + "2026-11-17,2026-11-17T23:30:00+01:00,2026-11-18T00:00:00+01:00" + rest + "30,timer\r\n"
        + "2026-11-18,2026-11-18T00:00:00+01:00,2026-11-18T00:45:00+01:00" + rest + "45,timer\r\n")
    #expect(oneDay == header
        + "2026-11-18,2026-11-18T00:00:00+01:00,2026-11-18T00:45:00+01:00" + rest + "45,timer\r\n")
}

@Test func `the part of a running entry that reaches now has an empty end and empty minutes`() throws {
    let tasks = try TwoTasks()
    let (desk, footer) = (tasks.desk, tasks.footer)
    try desk.entry(on: footer, local(11, 19, 23), nil)
    let rest = ",Acme,Web shop,,Fix the footer,,"

    let text = try csv(desk.report(reportWeek()))

    #expect(text == header
        + "2026-11-19,2026-11-19T23:00:00+01:00,2026-11-20T00:00:00+01:00" + rest + "60,timer\r\n"
        + "2026-11-20,2026-11-20T00:00:00+01:00," + rest + ",timer\r\n")
}

@Test func `a note with a comma, a quote and a line break is quoted and reads back as written`() throws {
    let tasks = try TwoTasks()
    let (desk, retry) = (tasks.desk, tasks.retry)
    let notes = ["Checkout, \"the redirect\" again\nthen the notes", "one\r\ntwo", "plain"]
    for (index, note) in notes.enumerated() {
        try desk.entry(on: retry, local(11, 16, 9 + index), local(11, 16, 10 + index), note: note)
    }

    let text = try csv(desk.report(reportWeek()))
    let read = csvRecords(text)

    #expect(text.contains(",\"Checkout, \"\"the redirect\"\" again\nthen the notes\",60,timer\r\n"))
    #expect(text.contains(",\"one\r\ntwo\",60,timer\r\n"))
    #expect(read.count == 4)
    #expect(read.allSatisfy { $0.count == 10 })
    #expect(read.first == OwnTaskReport.columns)
    #expect(read.dropFirst().map { $0[7] } == notes)
}

@Test func `a text field that starts like a formula gets a leading quote mark, the times never`() throws {
    let desk = try TaskDesk()
    desk.globex.name = "=Globex"
    desk.dataPlatform.name = "@Data platform, v2"
    let task = try desk.task("-1 \"minus\"", reference: "+GLX-101", in: desk.dataPlatform)
    try desk.entry(on: task, local(11, 16, 9), local(11, 16, 10), note: "\tindented")
    try desk.context.save()

    let text = try csv(desk.report(reportWeek()))
    let read = csvRecords(text)

    #expect(text.hasSuffix(
        ",'=Globex,\"'@Data platform, v2\",'+GLX-101,\"'-1 \"\"minus\"\"\",'\tindented,60,timer\r\n",
    ))
    #expect(read.last?[1] == "2026-11-16T09:00:00+01:00")
    #expect(read.last?[3 ... 7] == ["'=Globex", "'@Data platform, v2", "'+GLX-101", "'-1 \"minus\"", "'\tindented"])
}

@Test func `only the rows the filters show are written, with the task's current reference and title`() throws {
    let tasks = try TwoTasks()
    let (desk, retry, footer) = (tasks.desk, tasks.retry, tasks.footer)
    try desk.entry(on: footer, local(11, 16, 10), local(11, 16, 11))
    try desk.entry(on: retry, local(11, 17, 9), local(11, 17, 10))
    try desk.roster.edit(retry, title: "Retry the import", reference: "GLX-102", note: "")

    let globex = try csvRecords(csv(desk.report(reportWeek(), workspace: desk.globex.id))).dropFirst()
    let open = try csvRecords(csv(desk.report(reportWeek(), filter: .done))).dropFirst()

    #expect(globex.map { $0[3 ... 6] } == [["Globex", "Data platform", "GLX-102", "Retry the import"]])
    #expect(open.isEmpty)
}

@Test func `the day and times are written in the time zone given`() throws {
    let tasks = try TwoTasks()
    let (desk, footer) = (tasks.desk, tasks.footer)
    try desk.entry(on: footer, local(11, 17, 0, 30), local(11, 17, 1, 15))

    let text = try desk.report(reportWeek()).csv(timeZone: .gmt)

    #expect(text.hasSuffix(
        "\r\n2026-11-16,2026-11-16T23:30:00Z,2026-11-17T00:15:00Z,Acme,Web shop,,Fix the footer,,45,timer\r\n",
    ))
}
