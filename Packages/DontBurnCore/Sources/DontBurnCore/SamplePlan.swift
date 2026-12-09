import Foundation
import SwiftData

/// The day plan the Dev build gives the sample data with
/// `-DontBurnSamplePlan`, so a planned block can be seen becoming due within
/// a minute of launch, during a meeting too, and the panel without a plan.
/// `-DontBurnFixedTime` stops the clock, so nothing else ever becomes due.
/// Without the argument the sample plan is as it was.
///
/// The raw values are the values the argument takes.
public enum SamplePlan: String, Sendable {
    /// No planned block at all.
    case empty = "none"
    /// One more planned block, Acme on Web shop and `ACM-412`, following the
    /// first preset, for 30 minutes from a minute after launch.
    case soon
    /// The same block, from 10 minutes before launch, so it is due at once.
    case due
    /// The same block, from 30 seconds after launch, inside the meeting
    /// "Acme standup" of the Acme team calendar, from launch to 90 seconds
    /// after it, so it is announced when the meeting ends.
    case meeting

    /// The case `raw` names, or `nil` for any other value, or one longer
    /// than 16 characters, which is not read at all.
    public init?(launchArgument raw: String?) {
        guard let raw, raw.utf8.count <= 16 else { return nil }
        self.init(rawValue: raw)
    }

    /// Changes the sample set in `context`, seeded at `now`, and saves it:
    /// removes every planned block for ``empty``, otherwise adds the block.
    /// The block is added as it is, so it may overlap the running block of a
    /// ``TimerScenario`` or a meeting, as a block planned before them does.
    public func apply(to context: ModelContext, now: Date) throws {
        let planned = TimeBlockState.planned.rawValue
        guard self != .empty else {
            let blocks = FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.stateRaw == planned })
            for block in try context.fetch(blocks) {
                context.delete(block)
            }
            return try context.save()
        }
        guard let acme = try WorkspaceRoster(context: context).activeWorkspaces().first(where: { $0.name == "Acme" })
        else { return }
        let block = TimeBlock(workspace: acme, plannedStart: start(at: now), plannedMinutes: 30)
        context.insert(block)
        try block.assign(acme.projects?.first { $0.name == "Web shop" })
        try block.link(fitting: SampleData.issues[0])
        if let preset = try PresetRoster(context: context).presets().first {
            block.follow(preset)
        }
        try context.save()
    }

    /// The meetings it adds to the sample calendars at `now`: "Acme standup"
    /// for ``meeting``, otherwise none.
    public func meetings(at now: Date) -> [CalendarEvent] {
        guard self == .meeting else { return [] }
        return [CalendarEvent(
            id: "sample-acme-standup-\(Int(now.timeIntervalSince1970))", calendarID: SampleData.calendars[0].id,
            title: "Acme standup", start: Self.wholeSecond(now), end: Self.wholeSecond(now.addingTimeInterval(90)),
        )]
    }

    /// Where the block starts, at a whole second, as a notification keeps it.
    private func start(at now: Date) -> Date {
        switch self {
        case .empty, .soon: Self.wholeSecond(now.addingTimeInterval(60))
        case .due: Self.wholeSecond(now.addingTimeInterval(-10 * 60))
        case .meeting: Self.wholeSecond(now.addingTimeInterval(30))
        }
    }

    /// `date` moved on to the next whole second.
    private static func wholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.up))
    }
}
