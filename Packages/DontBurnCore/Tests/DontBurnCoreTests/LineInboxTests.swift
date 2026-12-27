import DontBurnCore
import Foundation
import Testing

// What a program prints comes in pieces of any size, before or after someone
// asks for the next line.

private struct Reason: Error, Equatable {
    let number: Int
}

@Test func `a line is handed out once its break came, whatever pieces it came in`() async throws {
    let inbox = LineInbox(limit: 100)

    inbox.take(Data("fir".utf8))
    inbox.take(Data("st\nsecond\nthi".utf8))
    inbox.take(Data("rd\n".utf8))

    #expect(try await inbox.next() == Data("first".utf8))
    #expect(try await inbox.next() == Data("second".utf8))
    #expect(try await inbox.next() == Data("third".utf8))
}

@Test func `a line separator inside a text does not cut a line`() async throws {
    let inbox = LineInbox(limit: 100)

    inbox.take(Data("one\u{2028}line\r\u{85}\n".utf8))

    #expect(try await inbox.next() == Data("one\u{2028}line\r\u{85}".utf8))
}

@Test(.timeLimit(.minutes(1)))
func `the one who waits gets the line that comes later`() async throws {
    let inbox = LineInbox(limit: 100)

    async let line = inbox.next()
    inbox.take(Data("late\n".utf8))

    #expect(try await line == Data("late".utf8))
}

@Test(.timeLimit(.minutes(1)))
func `the end reaches the one who waits, and everyone who asks later gets the first reason`() async {
    let inbox = LineInbox(limit: 100)

    await #expect(throws: Reason(number: 1)) {
        async let line = inbox.next()
        inbox.end(because: Reason(number: 1))
        _ = try await line
    }
    inbox.end(because: Reason(number: 2))
    inbox.take(Data("too late\n".utf8))
    await #expect(throws: Reason(number: 1)) { try await inbox.next() }
}

@Test func `a line that came before the end is still handed out`() async throws {
    let inbox = LineInbox(limit: 100)

    inbox.take(Data("answer\nhalf".utf8))
    inbox.end(because: Reason(number: 1))

    #expect(try await inbox.next() == Data("answer".utf8))
    await #expect(throws: Reason(number: 1)) { try await inbox.next() }
}

@Test func `the end of the program waits for the last of what it printed`() async throws {
    let inbox = LineInbox(limit: 100)

    inbox.finish(because: Reason(number: 1))
    inbox.take(Data("last\n".utf8))
    inbox.close()

    #expect(try await inbox.next() == Data("last".utf8))
    await #expect(throws: Reason(number: 1)) { try await inbox.next() }
}

@Test(.timeLimit(.minutes(1)))
func `a program that closed its output ends the inbox only once it is gone`() async {
    let inbox = LineInbox(limit: 100)

    inbox.close()

    await #expect(throws: Reason(number: 1)) {
        async let line = inbox.next()
        inbox.finish(because: Reason(number: 1))
        _ = try await line
    }
}

@Test func `more than the limit ends it, and what it did before is unknown`() async {
    let inbox = LineInbox(limit: 4)

    inbox.take(Data("12345".utf8))
    inbox.take(Data("\n".utf8))

    await #expect(throws: IssueTrackerError.noAnswer) { try await inbox.next() }
}
