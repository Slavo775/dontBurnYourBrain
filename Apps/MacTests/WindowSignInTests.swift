import DontBurnCore
import Foundation
import Security
import SwiftData
import Synchronization
import Testing

// Card #138: the window decides on Time review on every draw, and a refused
// Keychain read must not make macOS ask again by itself. The sign-ins never
// exist: the stand-in refuses every read and counts it.

/// A Keychain stand-in that refuses every read, as a denied prompt does, and counts the reads.
private final class RefusingKeychain: SecretStoring {
    private let count = Mutex(0)

    /// How many reads were asked for.
    var reads: Int {
        count.withLock { $0 }
    }

    func secret(for _: String) throws -> String? {
        count.withLock { $0 += 1 }
        throw SecretStoreError.keychain(errSecUserCanceled)
    }

    func save(_: String, for _: String) throws {
        throw SecretStoreError.keychain(errSecUserCanceled)
    }

    func removeSecret(for _: String) throws {}
}

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// What the window draws from the store: the sidebar's Time review and its
/// count, Time review's rows, Proposed, and the workspace form's rounding,
/// each asking `trackers` whether an account keeps time, as `MainWindow`,
/// `TimeReviewView`, `ProposedView` and `WorkspaceForm` do.
@MainActor
private struct WindowDraw: Equatable {
    let isReviewOffered: Bool
    let waiting: Int
    let rows: Int
    let isProposedOffered: Bool
    let isRoundingOffered: Bool

    init(_ trackers: TrackerConnections, in context: ModelContext, now: Date) throws {
        let keepsTime = { trackers.keepsTime($0) }
        isReviewOffered = try TimeReview.isOffered(in: context, keepsTime: keepsTime)
        waiting = try TimeReview.waitingCount(in: context, now: now, calendar: utc, keepsTime: keepsTime)
        rows = try TimeReview(day: now, in: context, now: now, calendar: utc, keepsTime: keepsTime).rows.count
        let projects = try context.fetch(FetchDescriptor<Project>())
        isProposedOffered = try ProposedTime.isOffered(
            log: SessionScenario.list.agentTime(projects: projects, now: now), in: context, now: now, calendar: utc,
            keepsTime: keepsTime,
        )
        let acme = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
        isRoundingOffered = TimeReview.isOffered(for: acme, keepsTime: keepsTime)
    }
}

@MainActor
struct WindowSignInTests {
    @Test func `after a refused read, redraws, saves and the end of a block read the Keychain no more`() async throws {
        let keychain = RefusingKeychain()
        let trackers = TrackerConnections(secrets: RememberedSecrets(keychain), isSample: false)
        // Kept for the whole test: SwiftData resets the models of a container that is gone.
        let container = try ModelStore.inMemory()
        let context = container.mainContext
        try SampleData.seed(into: context, now: Sample.start, calendar: utc)
        let before = try WindowDraw(trackers, in: context, now: Sample.start)
        #expect(keychain.reads == 0)

        // He presses Send, and denies the prompt.
        let review = try TimeReview(day: Sample.start, in: context, now: Sample.start, calendar: utc) {
            trackers.keepsTime($0)
        }
        _ = try await trackers.worklogSender(in: context).prepare(review)
        #expect(keychain.reads == 1)

        for _ in 0 ..< 3 {
            #expect(try WindowDraw(trackers, in: context, now: Sample.start) == before)
        }
        try context.save()
        let engine = TimerEngine(context: context)
        let acme = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
        try engine.start(acme, minutes: 25, at: Sample.start)
        try engine.startBreak(at: Sample.start.addingTimeInterval(10 * 60))
        // The block ends at its planned end, and the engine saves the store.
        #expect(try engine.settle(at: Sample.start.addingTimeInterval(30 * 60)) == .idle)
        let after = try WindowDraw(trackers, in: context, now: Sample.start.addingTimeInterval(30 * 60))

        #expect(keychain.reads == 1)
        #expect(before.isReviewOffered && after.isReviewOffered)
        #expect(before.waiting > 0 && after.waiting == before.waiting)
        #expect(before.isProposedOffered)
        #expect(before.isRoundingOffered)
        withExtendedLifetime(container) {}
    }

    @Test func `with no tracker connected, the window shows no Time review and reads nothing`() throws {
        let keychain = RefusingKeychain()
        let trackers = TrackerConnections(secrets: RememberedSecrets(keychain), isSample: false)
        // Kept for the whole test: SwiftData resets the models of a container that is gone.
        let container = try ModelStore.inMemory()
        let context = container.mainContext
        try SampleData.seed(into: context, now: Sample.start, calendar: utc)
        for account in try context.fetch(FetchDescriptor<TrackerAccount>()) {
            context.delete(account)
        }
        try context.save()

        let draw = try WindowDraw(trackers, in: context, now: Sample.start)

        #expect(!draw.isReviewOffered)
        #expect(draw.waiting == 0)
        #expect(draw.rows == 0)
        #expect(!draw.isProposedOffered)
        #expect(!draw.isRoundingOffered)
        #expect(keychain.reads == 0)
        withExtendedLifetime(container) {}
    }
}
