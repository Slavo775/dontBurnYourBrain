@testable import DontBurnCore
import Foundation
import Testing

// Card #266: what each line of the picker does to the issue it is picked for,
// the same in every place the picker shows.

private let address = URL(filePath: "/browse/ACM-412")

@Test func `opening the current issue opens its address, and choosing one takes it`() {
    let issue = acmeIssue(436, "Payment page times out")

    #expect(IssuePicker.Row.open(key: "ACM-412", address: address).choice == .open(address))
    #expect(IssuePicker.Row.issue(issue).choice == .take(issue))
    #expect(IssuePicker.Row.use(issue).choice == .take(issue))
    #expect(IssuePicker.Row.takeOff(key: "ACM-412").choice == .take(nil))
}

@Test(arguments: [
    .heading(.earlier), .loading(.assigned), .failed(.found), .noMatch, .noIssues, .newTask,
    .step(.finish, key: "ACM-412"), .step(.note, key: "ACM-412"),
] as [IssuePicker.Row])
func `a heading, a status line and a line to another page do nothing to the issue`(row: IssuePicker.Row) {
    #expect(row.choice == nil)
}

@Test func `every line that does something to the issue can be chosen by the keys`() {
    let issue = acmeIssue(436, "Payment page times out")
    let rows: [IssuePicker.Row] = [
        .open(key: "ACM-412", address: address), .takeOff(key: "ACM-412"), .use(issue), .issue(issue),
    ]

    #expect(rows.filter(\.isChoosable) == rows)
}
