@testable import DontBurnCore
import Foundation
import Testing

// Card #258: what a burst of hook events may do only once in a while, with the time passed in.

@Test func `the first comes at once, and the next no sooner than the interval after it`() {
    var pace = Pace(atMostEvery: 60)

    #expect(pace.wait(at: at(0)) == 0)
    let first = pace.take(at: at(0))
    let early = pace.take(at: at(0.5))
    #expect(first)
    #expect(!early)
    #expect(pace.wait(at: at(0.75)) == 15)

    let next = pace.take(at: at(1))
    #expect(next)
    #expect(pace.wait(at: at(1)) == 60)
}

@Test func `a thousand events in ten minutes get through once a minute`() {
    var pace = Pace(atMostEvery: 60)

    let taken = (0 ..< 1000).filter { pace.take(at: at(Double($0) / 100)) }

    #expect(taken.count == 10)
    #expect(taken.first == 0)
}

@Test func `a clock that was set back never holds it up`() {
    var pace = Pace(atMostEvery: 60)
    _ = pace.take(at: at(100))

    #expect(pace.wait(at: at(40)) == 0)
    let taken = pace.take(at: at(40))
    #expect(taken)
    #expect(pace.wait(at: at(40)) == 60)
}
