import DontBurnCore
import Foundation
import Testing

/// Settings, General's working hours: kept in this Mac's defaults, read again
/// at the next start, and never set to hours that make no working day. Each
/// test has a defaults suite of its own, removed when it ends.
@MainActor
struct WorkingHoursSettingTests {
    private let name = "WorkingHoursSettingTests.\(UUID().uuidString)"

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test func `with nothing kept, and with the sample data's memory, the hours are 9:00 to 17:00`() throws {
        #expect(WorkingHoursSetting(defaults: nil).hours == .standard)
        try withDefaults { defaults in
            #expect(WorkingHoursSetting(defaults: defaults).hours == .standard)
        }
    }

    @Test func `hours that are set are kept, and read again at the next start`() throws {
        try withDefaults { defaults in
            let setting = WorkingHoursSetting(defaults: defaults)
            let early = WorkingHours(start: 8 * 60, end: 16 * 60 + 30)

            #expect(setting.set(early))

            #expect(setting.hours == early)
            #expect(defaults.integer(forKey: WorkingHoursSetting.startKey) == 480)
            #expect(defaults.integer(forKey: WorkingHoursSetting.endKey) == 990)
            #expect(WorkingHoursSetting(defaults: defaults).hours == early)
        }
    }

    @Test(arguments: [
        WorkingHours(start: 9 * 60, end: 9 * 60), WorkingHours(start: 17 * 60, end: 9 * 60),
        WorkingHours(start: -15, end: 9 * 60), WorkingHours(start: 9 * 60, end: 24 * 60 + 15),
        WorkingHours(start: 540, end: 550),
    ])
    func `hours that make no working day are refused, and the kept ones stay`(invalid: WorkingHours) throws {
        try withDefaults { defaults in
            let setting = WorkingHoursSetting(defaults: defaults)
            let kept = WorkingHours(start: 10 * 60, end: 18 * 60)
            setting.set(kept)

            #expect(!setting.set(invalid))

            #expect(setting.hours == kept)
            #expect(WorkingHoursSetting(defaults: defaults).hours == kept)
        }
    }

    @Test func `kept hours that make no working day, too short or half kept, are read as 9:00 to 17:00`() throws {
        try withDefaults { defaults in
            defaults.set(18 * 60, forKey: WorkingHoursSetting.startKey)
            defaults.set(9 * 60, forKey: WorkingHoursSetting.endKey)
            #expect(WorkingHoursSetting(defaults: defaults).hours == .standard)

            defaults.removeObject(forKey: WorkingHoursSetting.endKey)
            #expect(WorkingHoursSetting(defaults: defaults).hours == .standard)

            // Ten minutes, shorter than a quarter hour.
            defaults.set(0, forKey: WorkingHoursSetting.startKey)
            defaults.set(10, forKey: WorkingHoursSetting.endKey)
            #expect(WorkingHoursSetting(defaults: defaults).hours == .standard)
        }
    }

    @Test func `the sample data's hours change in memory and are gone at the next start`() {
        let setting = WorkingHoursSetting(defaults: nil)

        #expect(setting.set(WorkingHours(start: 7 * 60, end: 15 * 60)))

        #expect(setting.hours == WorkingHours(start: 7 * 60, end: 15 * 60))
        #expect(WorkingHoursSetting(defaults: nil).hours == .standard)
    }
}
