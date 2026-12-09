public extension Workspace {
    /// The workspace's own working hours, or `nil` when it has none, so it
    /// works the day's hours of Settings, General.
    ///
    /// Kept in ``SchemaV10/Workspace/workingHoursStart`` and
    /// ``SchemaV10/Workspace/workingHoursEnd``. A stored pair that makes no
    /// valid hours, see ``WorkingHours/isValid``, reads as none: one of the
    /// two missing, as when two devices each changed one before they synced,
    /// an end at or before the start, or one past midnight. Setting `nil`
    /// clears both.
    var workingHours: WorkingHours? {
        get {
            guard let workingHoursStart, let workingHoursEnd else { return nil }
            let hours = WorkingHours(start: workingHoursStart, end: workingHoursEnd)
            return hours.isValid ? hours : nil
        }
        set {
            workingHoursStart = newValue?.start
            workingHoursEnd = newValue?.end
        }
    }
}
