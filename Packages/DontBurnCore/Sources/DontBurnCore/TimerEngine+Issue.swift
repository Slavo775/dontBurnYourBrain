import Foundation
import SwiftData

public extension TimerEngine {
    /// How young a running work entry may be, in seconds, to take a new
    /// issue itself rather than end. See ``changeIssue(to:at:)``.
    static let relabelSeconds: TimeInterval = 60

    /// Names `issue` for the running block at `now`, as its project takes
    /// it, see ``Issue/linkable(for:)``, or takes the block's issue off with
    /// `nil`. Allowed while a block runs, paused or not.
    ///
    /// While working, the running entry ends at `now` and one of its kind
    /// starts at the same instant with the new issue, unless it started less
    /// than ``relabelSeconds`` before `now`: then it takes the new issue
    /// itself. While paused or on a break only the block changes, so the
    /// next work entry takes the new issue, and a running break keeps the
    /// one it started with. An issue with the block's own key changes
    /// nothing. Throws an ``IssueLinkError`` before changing anything when
    /// the issue does not fit the block's project, or its time is not
    /// tracked. Taking the issue off is always allowed.
    func changeIssue(to issue: Issue?, at now: Date) throws {
        let (block, state) = try current(at: now, allowed: [.working, .paused, .onBreak])
        try issue?.checkLinkable(for: block.project)
        guard block.issueLink?.key != issue?.key else { return }
        try block.link(fitting: issue)
        if state == .working, let open = openEntry(of: block) {
            if now.timeIntervalSince(open.start) < Self.relabelSeconds {
                try open.link(fitting: issue)
            } else {
                begin(open.kind, in: block, at: close(open, at: now))
            }
        }
        try context.save()
    }

    /// The running block, or, when none runs, the one that ended last, or
    /// `nil` before the first. Call it after ``settle(at:)``.
    func latestBlock() throws -> TimeBlock? {
        if let running = try runningBlock() {
            return running
        }
        let (done, work) = (TimeBlockState.done.rawValue, TimeEntryKind.work.rawValue)
        var descriptor = FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.stateRaw == done && $0.kindRaw == work },
            sortBy: [SortDescriptor(\.plannedStart, order: .reverse)],
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
