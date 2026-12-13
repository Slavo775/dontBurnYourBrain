import DontBurnCore
import Foundation
import Observation

/// The day's hours, one start and one end for every day, as Settings,
/// General sets them, for each workspace without hours of its own, see
/// ``SchemaV10/Workspace/workingHours``. With no own hours anywhere they are
/// the working day, whose length is the day plan's target.
///
/// Kept in this Mac's defaults, so each Mac has its own and nothing syncs
/// them. Until he sets them they are ``WorkingHours/standard``, 9:00 to 17:00,
/// and so are stored hours that make no working day.
@MainActor
@Observable
final class WorkingHoursSetting {
    static let startKey = "workingHours.start"
    static let endKey = "workingHours.end"

    /// The hours as they stand.
    private(set) var hours: WorkingHours

    @ObservationIgnored private let defaults: UserDefaults?

    /// The hours kept in `defaults`, or in memory when it is `nil`, as for the sample data.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        let kept = WorkingHours(
            start: defaults?.object(forKey: Self.startKey) as? Int ?? -1,
            end: defaults?.object(forKey: Self.endKey) as? Int ?? -1,
        )
        hours = kept.isValid ? kept : .standard
    }

    /// Takes `hours` and keeps them, or refuses hours that end at or before
    /// they start, or reach past midnight, and changes nothing. Returns
    /// whether it took them.
    @discardableResult
    func set(_ hours: WorkingHours) -> Bool {
        guard hours.isValid else { return false }
        self.hours = hours
        defaults?.set(hours.start, forKey: Self.startKey)
        defaults?.set(hours.end, forKey: Self.endKey)
        return true
    }
}
