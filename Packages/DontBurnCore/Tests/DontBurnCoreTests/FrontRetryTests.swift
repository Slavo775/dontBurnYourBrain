@testable import DontBurnCore
import Foundation
import Testing

/// The app that was in front when the app asked to come forward.
private let source: Int32 = 501
/// Any other app, such as one the user switched to.
private let other: Int32 = 777
private let asked = Date(timeIntervalSinceReferenceDate: 788_000_000)

struct FrontRetryTests {
    @Test(arguments: [0, 0.003, 0.011, 0.5, 0.999] as [TimeInterval])
    func `the app in front taking the front back before this app is active asks again within the limit`(
        after: TimeInterval,
    ) {
        #expect(FrontRetry.asksAgain(
            activated: source, source: source, isAppActive: false, asked: asked, now: asked + after,
        ))
    }

    @Test(arguments: [0, 0.011, 0.999, 1, 5] as [TimeInterval])
    func `this app already active never asks again`(after: TimeInterval) {
        #expect(!FrontRetry.asksAgain(
            activated: source, source: source, isAppActive: true, asked: asked, now: asked + after,
        ))
    }

    @Test(arguments: [false, true])
    func `another app becoming active never asks again, the user's switch stands`(isAppActive: Bool) {
        #expect(!FrontRetry.asksAgain(
            activated: other, source: source, isAppActive: isAppActive, asked: asked, now: asked + 0.011,
        ))
    }

    @Test(arguments: [1, 1.001, 2, 3600] as [TimeInterval])
    func `the app in front taking the front back at the limit or later asks nothing`(after: TimeInterval) {
        #expect(!FrontRetry.asksAgain(
            activated: source, source: source, isAppActive: false, asked: asked, now: asked + after,
        ))
    }
}
