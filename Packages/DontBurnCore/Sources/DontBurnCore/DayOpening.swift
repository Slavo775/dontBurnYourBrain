import Foundation

/// Whether Today shows its day on the timeline or as the list: as its
/// Timeline/List switch chose, or, until it chooses, as the day opens. An
/// earlier day opens on its timeline when its plan compares, see
/// ``PastPlan/compares``. Today and a later day open on it when a calendar
/// counts or the day has a planned block or break. Each other day opens on
/// its list.
public struct DayOpening: Equatable, Sendable {
    /// Whether the list shows, as chosen, or `nil` while the day opens as it does.
    private var showsList: Bool?

    /// A day as it opens, before any choice: at a launch, from the sidebar,
    /// or from a bar in History.
    public init() {}

    /// Whether the timeline shows for a day of `kind`: as chosen, otherwise
    /// as the day opens. `calendarCounts` while a calendar counts, which an
    /// earlier day does not read. `hasPlan` while today or a later day has a
    /// planned block or break, or an earlier day a plan that compares, read
    /// only when neither the choice nor `calendarCounts` decides.
    public func showsTimeline(on kind: ShownDay.Kind, calendarCounts: Bool, hasPlan: @autoclosure () -> Bool) -> Bool {
        showsList.map(!) ?? (kind == .past ? hasPlan() : calendarCounts || hasPlan())
    }

    /// Takes a press of a day button, or of its key, that ``ShownDay``
    /// took, which reached a day of `kind`. A step to today or a later day
    /// shows its timeline, and one to an earlier day opens it as it does.
    /// "Back to today", ``ShownDay/Intent/today``, keeps the choice.
    public mutating func press(_ intent: ShownDay.Intent, reaching kind: ShownDay.Kind) {
        guard intent != .today else { return }
        showsList = kind == .past ? nil : false
    }

    /// Takes the switch's choice: the list while `showsList`, otherwise the timeline.
    public mutating func choose(showsList: Bool) {
        self.showsList = showsList
    }

    /// Keeps the view a change of the plan was asked for on, the list while
    /// `onList`, otherwise the timeline, so a first planned block keeps the
    /// list and the last one removed keeps the timeline.
    public mutating func notePlanChange(onList: Bool) {
        showsList = onList
    }
}
