import DontBurnCore
import Foundation
import Testing

// Card #259: the hook channel drops what comes above a fixed number of
// messages in a second, and says how many it dropped.

private let start = Date(timeIntervalSince1970: 1_768_466_490)

/// How many of `count` messages, all at `now`, pass `limit`.
private func passing(_ count: Int, _ limit: inout RateLimit, at now: Date) -> Int {
    (0 ..< count).count { _ in limit.take(at: now) }
}

@Test func `a burst brings no more than the limit, and the rest is counted once`() {
    var limit = RateLimit(mostPerSecond: 200)

    #expect(passing(10000, &limit, at: start) == 200)
    #expect(limit.takeDropped() == 9800)
    #expect(limit.takeDropped() == 0)
}

@Test func `the next second lets as many through again`() {
    var limit = RateLimit(mostPerSecond: 200)

    #expect(passing(300, &limit, at: start) == 200)
    #expect(passing(300, &limit, at: start.addingTimeInterval(0.999)) == 0)
    #expect(passing(300, &limit, at: start.addingTimeInterval(1)) == 200)
    #expect(limit.takeDropped() == 500)
}

@Test func `an ordinary pace loses nothing`() {
    var limit = RateLimit(mostPerSecond: 200)
    let passed = (0 ..< 1000).count { limit.take(at: start.addingTimeInterval(Double($0) / 150)) }

    #expect(passed == 1000)
    #expect(limit.takeDropped() == 0)
}

@Test func `a clock set back does not hold the messages up`() {
    var limit = RateLimit(mostPerSecond: 2)

    #expect(passing(3, &limit, at: start) == 2)
    #expect(passing(3, &limit, at: start.addingTimeInterval(-3600)) == 2)
    #expect(limit.takeDropped() == 2)
}

@Test func `a limit below one lets one through`() {
    var limit = RateLimit(mostPerSecond: 0)

    #expect(limit.mostPerSecond == 1)
    #expect(passing(2, &limit, at: start) == 1)
}
