@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212: History's CSV file names an own task by its reference, else its
// title, never by its identifier. Same columns; a tracker's rows unchanged.

/// The issue and issue title fields of `entry`'s row in History's file.
private func issueFields(_ entry: TimeEntry) -> [String] {
    let record = csvRecords(EntryExport.csv([entry], timeZone: prague.timeZone)).last ?? []
    return record.count == 11 ? Array(record[7 ... 8]) : record
}

@Test func `an own task's row holds its reference and title, or its title twice, never its identifier`() throws {
    let desk = try TaskDesk()
    let retry = try desk.task("Retry the nightly import", reference: "GLX-101", in: desk.dataPlatform)
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let referenced = try desk.entry(on: retry, local(11, 17, 9), local(11, 17, 10))
    let titled = try desk.entry(on: footer, local(11, 17, 10), local(11, 17, 11))

    let text = EntryExport.csv([referenced, titled], timeZone: prague.timeZone)

    #expect(issueFields(referenced) == ["GLX-101", "Retry the nightly import"])
    #expect(issueFields(titled) == ["Fix the footer", "Fix the footer"])
    #expect(!text.contains(retry.id.uuidString) && !text.contains(footer.id.uuidString))
    #expect(csvRecords(text).allSatisfy { $0.count == 11 })
    #expect(csvRecords(text).first == EntryExport.columns)
}

@Test func `an own task's row follows its current reference and title`() throws {
    let desk = try TaskDesk()
    let retry = try desk.task("Retry the nightly import", reference: "GLX-101", in: desk.dataPlatform)
    let entry = try desk.entry(on: retry, local(11, 17, 9), local(11, 17, 10))

    try desk.roster.edit(retry, title: "Retry the import twice", reference: "", note: "")

    #expect(issueFields(entry) == ["Retry the import twice", "Retry the import twice"])
}

@Test func `a task gone on another device reads by the title its link saved`() throws {
    let desk = try TaskDesk()
    let retry = try desk.task("Retry the nightly import", reference: "GLX-101", in: desk.dataPlatform)
    let entry = try desk.entry(on: retry, local(11, 17, 9), local(11, 17, 10))
    let id = retry.id.uuidString

    // As a deletion synced from another device leaves this device's link behind.
    desk.context.delete(retry)
    try desk.context.save()

    #expect(issueFields(entry) == ["Retry the nightly import", "Retry the nightly import"])
    #expect(!EntryExport.csv([entry], timeZone: prague.timeZone).contains(id))
}

@Test func `a tracker's row keeps its key and the title saved with its link`() throws {
    let desk = try TaskDesk()
    let jira = try desk.issues.webShopEntry(0, 60, on: issue412)
    let typed = try insert(desk.context, desk.acme, at(60), at(90))
    try typed.link(typed413)

    #expect(issueFields(jira) == ["ACM-412", "Checkout redirect loops on the payment page"])
    #expect(issueFields(typed) == ["ACM-413", ""])
}

@Test func `an own task's reference and title are guarded like the other text fields`() throws {
    let desk = try TaskDesk()
    let task = try desk.task("@cmd, x", reference: "=1+1", in: desk.dataPlatform)
    let untitled = try desk.task("-5", in: desk.dataPlatform)
    let guarded = try desk.entry(on: task, local(11, 17, 9), local(11, 17, 10))
    let plain = try desk.entry(on: untitled, local(11, 17, 10), local(11, 17, 11))

    let text = EntryExport.csv([guarded, plain], timeZone: prague.timeZone)

    #expect(text.contains(",Data platform,'=1+1,\"'@cmd, x\",,timer\r\n"))
    #expect(text.contains(",Data platform,'-5,'-5,,timer\r\n"))
    #expect(issueFields(guarded) == ["'=1+1", "'@cmd, x"])
}
