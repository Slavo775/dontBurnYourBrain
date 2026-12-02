import DontBurnCore
import SwiftData
import SwiftUI

/// A project's Tracker row and its place row, such as Board, in the project
/// form's grid. They show only once a tracker is connected, so without one
/// nothing in the form mentions trackers.
struct ProjectTrackerRows: View {
    @Bindable var project: Project
    let trackers: TrackerSetup
    let save: () -> Void

    @Query(sort: \TrackerAccount.displayName) private var accounts: [TrackerAccount]

    var body: some View {
        if !accounts.isEmpty {
            GridRow {
                label("Tracker")
                Picker("Tracker", selection: accountSelection) {
                    Text("None").tag(UUID?.none)
                    ForEach(accounts) { account in
                        Text(verbatim: "\(account.displayName) (\(account.kind.name))").tag(UUID?.some(account.id))
                    }
                }
                .labelsHidden()
                // As wide as its name, and cut off rather than wider than the form, as Rhythm is.
                .buttonSizing(.fitted)
            }
            if let account = project.trackerAccount {
                // The kind names its place, such as Board or Project. The key is not a
                // literal here, so the catalog keeps both words by hand.
                let placeName = LocalizedStringKey(account.kind.placeName)
                GridRow {
                    label(placeName)
                    PlacePicker(project: project, account: account, trackers: trackers, title: placeName, save: save)
                }
            }
        }
    }

    /// The project's tracker account by id. Choosing another, or None, drops its place.
    private var accountSelection: Binding<UUID?> {
        Binding {
            project.trackerAccount?.id
        } set: { id in
            project.useTracker(accounts.first { $0.id == id })
            save()
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.trailing)
    }
}

/// The place row, such as Board: a pop-up of the places the project's
/// tracker lists, loaded when the row shows, which reads the account's
/// secret, off the main actor. While it loads, and when it fails, the row is
/// one line, and the rest of the form works as before.
private struct PlacePicker: View {
    @Bindable var project: Project
    let account: TrackerAccount
    let trackers: TrackerSetup
    /// The row's label, which VoiceOver reads for the pop-up too.
    let title: LocalizedStringKey
    let save: () -> Void

    @State private var places: [TrackerPlace]?
    @State private var failure: Text?

    var body: some View {
        Group {
            if let places {
                Picker(title, selection: scope) {
                    Text("None").tag(String?.none)
                    ForEach(places) { place in
                        Text(verbatim: place.name).tag(String?.some(place.id))
                    }
                    // A place the tracker no longer lists, such as a closed board, is kept until changed.
                    if let current = project.trackerScope, !places.contains(where: { $0.id == current }) {
                        Text("Not in the list").tag(String?.some(current))
                    }
                }
                .labelsHidden()
                .buttonSizing(.fitted)
            } else if let failure {
                failure
                    .foregroundStyle(.secondary)
            } else {
                Text("Loading the list…")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: account.id) { await load() }
    }

    private var scope: Binding<String?> {
        Binding {
            project.trackerScope
        } set: {
            project.trackerScope = $0
            save()
        }
    }

    private func load() async {
        places = nil
        failure = nil
        let kind = account.kind
        do {
            places = try await trackers.tracker(for: account).places()
        } catch {
            // A row that went away, or another account chosen, shows nothing of this load.
            if !Task.isCancelled {
                failure = trackerMessage(error, kind: kind)
            }
        }
    }
}
