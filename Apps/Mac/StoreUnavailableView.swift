import DontBurnCore
import SwiftUI

/// Why the store is not open.
enum StoreProblem {
    /// It could not be opened, for a reason only the log has.
    case unreadable
    /// It is from before the versions this app opens, see ``DontBurnCore/ModelStoreError/tooOld``.
    case tooOld

    /// The problem `error`, from opening the store, means.
    init(_ error: any Error) {
        self = error as? ModelStoreError == .tooOld ? .tooOld : .unreadable
    }

    /// What is wrong, as the heading where the data would show.
    var title: LocalizedStringKey {
        switch self {
        case .unreadable: "The data could not be opened"
        case .tooOld: "The data is from before version 0.5.0"
        }
    }
}

extension EnvironmentValues {
    /// Why the store is not open, for the places that say so. Means nothing while it is.
    @Entry var storeProblem = StoreProblem.unreadable
}

/// Stands where the store's data would show while the store is not open: what
/// is wrong, and what follows from it here, or, for data that is too old, what to do.
struct StoreUnavailableView: View {
    /// What can't be done here meanwhile.
    let consequence: LocalizedStringKey

    @Environment(\.storeProblem) private var problem

    init(_ consequence: LocalizedStringKey) {
        self.consequence = consequence
    }

    var body: some View {
        ContentUnavailableView(problem.title, systemImage: "exclamationmark.triangle", description: description)
    }

    private var description: Text {
        switch problem {
        case .unreadable: Text(consequence)
        case .tooOld: Text("Nothing in it was changed. Open it once with version 0.5.4, then update the app again.")
        }
    }
}

#if DEBUG
#Preview("Not opened") {
    StoreUnavailableView("Entries can't be shown or changed right now.")
}

#Preview("Too old") {
    StoreUnavailableView("Entries can't be shown or changed right now.")
        .environment(\.storeProblem, .tooOld)
}
#endif
