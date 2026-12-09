import DontBurnCore
import Foundation

// How the custom block form's pop-ups name their choices.

/// A block length such as `25 min`, `1 h` or `1 h 30`, already localized.
func blockLength(_ minutes: Int) -> String {
    let hours = minutes / 60
    let rest = minutes % 60
    if hours == 0 {
        return String(localized: "\(minutes) min")
    }
    if rest == 0 {
        return String(localized: "\(hours) h")
    }
    return String(localized: "\(hours) h \(String(format: "%02d", rest))")
}

/// A preset as a pop-up lists it.
struct PresetName: Identifiable, Equatable {
    let id: FocusPreset.ID
    /// The name shown, see ``Swift/String/shownName``.
    let name: String

    init(_ preset: FocusPreset) {
        id = preset.id
        name = preset.name.shownName
    }
}
