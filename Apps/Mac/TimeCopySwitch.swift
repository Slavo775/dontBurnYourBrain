import DontBurnCore
import os
import SwiftData
import SwiftUI

/// Whether a project's time is also written to the Tasks app, beside the
/// project's own tracker, in the project's form, as its Track time switch
/// shows. On asks in a sheet which project there takes it. Under it stands
/// since when and where to, what keeps it from going, and, once a try
/// failed, why, with a button that tries again. While it is off and the
/// Tasks app sends the project's time, it says so.
struct TimeCopySwitch: View {
    let project: Project
    /// The Tasks app's account, see ``DontBurnCore/TimeCopyRoster/account(for:among:)``.
    let account: TrackerAccount
    let connections: TrackerConnections

    @Environment(\.modelContext) private var context
    @Query private var places: [TimeCopyPlace]
    /// The time of every project that is not there as it is here, the latest day first.
    @Query(filter: #Predicate<TimeCopy> { $0.failureRaw != nil }, sort: \TimeCopy.day, order: .reverse)
    private var failed: [TimeCopy]
    /// Whether the sheet that asks where to shows.
    @State private var isChoosing = false
    /// The projects there, whose names it shows, or none before they are known.
    @State private var scopes: [TrackerScope] = []

    private var place: TimeCopyPlace? {
        TimeCopyRoster.place(of: project, in: account, among: places)
    }

    private var isOn: Binding<Bool> {
        Binding {
            place != nil
        } set: { isOn in
            if isOn {
                isChoosing = true
            } else {
                stop()
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Also write its time to the Tasks app", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Group {
                if let place {
                    Text("""
                    Its time from \(place.since.formatted(.dateTime.day().month(.wide))) on goes there too, \
                    to \(scopes.shownName(of: place.scope)).
                    """)
                } else if let site = scopes.named(as: project.name)?.siteOfTime(of: project) {
                    Text("""
                    Tasks sends this project's time to \(site), but does not get it from here yet. \
                    Switch this on, and Tasks sends it for you.
                    """)
                } else {
                    Text("Also writes its time there, so its report has all your work.")
                }
            }
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let place {
                state(at: place)
            }
        }
        .font(.callout)
        .task(id: place?.scope) {
            // Without an answer it goes on showing the short name. What keeps the time from going is said below.
            scopes = await (try? connections.tracker(for: account, in: context).scopes()) ?? scopes
            await connections.askForwarding(in: context)
        }
        .sheet(isPresented: $isChoosing) {
            TimeCopySheet(
                choice: connections.choice(forTimeOf: project, into: account, in: context),
                writesTime: connections.writesTime.since != nil,
            ) {
                isChoosing = false
            }
        }
    }

    /// Who may read what is at `place`, and what keeps the time from going there, or nothing when all is well.
    @ViewBuilder private func state(at place: TimeCopyPlace) -> some View {
        let mine = TimeCopyRoster.failures(at: place, among: failed)
        if TimeCopyRoster.mayShowTitles(of: project, at: place) {
            TitlesMayShow()
        }
        if connections.writesTime.since == nil {
            Text("Nothing goes while “Write time by itself” is off, in Trackers.")
                .foregroundStyle(Color.warn)
                .fixedSize(horizontal: false, vertical: true)
        } else if let failed = mine.first(where: { !$0.isChangedThere }), let failure = failed.failure {
            Text(verbatim: failure.message)
                .foregroundStyle(Color.bad)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") {
                // Days that waited behind it are looked at anyway.
                connections.writesTime.tryAgain(Set(mine.filter { !$0.isChangedThere }.map(\.day)))
            }
        } else if let day = mine.first?.day {
            // It waits for no click, unlike such a row of Time review.
            Text("""
            Time of \(day.formatted(.dateTime.day().month(.wide))) was changed there by hand, \
            so it stays as it is there.
            """)
            .foregroundStyle(Color.warn)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stop() {
        do {
            try TimeCopyRoster(context: context).stop(project)
        } catch {
            Logger.app("workspaces")
                .error("Could not switch off where a project's time also goes: \(error.localizedDescription)")
        }
    }
}

/// Says from which day on a project has time that waited to be copied to
/// the Tasks app when that became the project's own tracker, so it never got
/// there, or nothing when there is none. It holds its own space above, so it
/// leaves no gap while it is empty. See
/// ``DontBurnCore/TimeCopyRoster/firstDayLeftOut(of:in:now:calendar:)``.
struct TimeLeftOutNote: View {
    let project: Project
    let account: TrackerAccount

    @Environment(\.modelContext) private var context
    @Query private var places: [TimeCopyPlace]
    @State private var day: Date?

    /// What it looks again after.
    private struct Look: Equatable {
        let projectID: UUID
        let accountID: UUID
        let waitsSince: Date?
    }

    var body: some View {
        // Not a group: with nothing in it, SwiftUI would never run the task.
        VStack(alignment: .leading, spacing: 0) {
            if let day {
                Text("""
                Time from \(day.formatted(.dateTime.day().month(.wide))) on never got to the Tasks app, and time \
                without a task no longer goes there. Give its entries a task there, and it can go.
                """)
                .font(.callout)
                .foregroundStyle(Color.warn)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            }
        }
        .task(id: Look(
            projectID: project.id, accountID: account.id,
            waitsSince: TimeCopyRoster.place(of: project, in: account, among: places)?.waitsSince,
        )) {
            do {
                day = try TimeCopyRoster(context: context).firstDayLeftOut(
                    of: project, in: account, now: DontBurnApp.fixedTime ?? .now, calendar: .current,
                )
            } catch {
                day = nil
                Logger.app("workspaces")
                    .error("Could not read what never got to the second tracker: \(error.localizedDescription)")
            }
        }
    }
}

extension TrackerConnections {
    /// The choice of where in `account` the time of `project` also goes, kept in `context`.
    func choice(
        forTimeOf project: Project, into account: TrackerAccount, in context: ModelContext,
    ) -> TimeCopyChoice {
        TimeCopyChoice(for: project, into: account, in: context, calendar: .current) { [self] in
            try tracker(for: account, in: context)
        }
    }
}

/// The sheet that asks which project of the Tasks app also takes a
/// project's time, before any goes there. It follows ``MoveTasksSheet``,
/// and the rules are ``DontBurnCore/TimeCopyChoice``'s.
struct TimeCopySheet: View {
    @State var choice: TimeCopyChoice
    /// Whether time goes there by itself, without which none goes.
    let writesTime: Bool
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Also write the time of \(choice.project.name.shownName) to the Tasks app?")
                .font(.headline)
            switch choice.stage {
            case .loading:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading…")
                        .foregroundStyle(Color.muted)
                }
                buttons { EmptyView() }
            case .ready, .starting, .started:
                WhereTimeGoes(choice: choice, writesTime: writesTime)
                buttons {
                    Button("Write it there") {
                        // Not the view's task: once pressed, it is done.
                        Task {
                            await choice.start(at: DontBurnApp.fixedTime ?? .now)
                            if case .started = choice.stage {
                                close()
                            }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isReady)
                }
            case let .failed(error):
                Text(error.trackerMessage(for: .tasksApp))
                    .foregroundStyle(Color.bad)
                    .fixedSize(horizontal: false, vertical: true)
                buttons {
                    Button("Try again") {
                        Task { await choice.load() }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
        .task { await choice.load() }
    }

    private var isReady: Bool {
        if case .ready = choice.stage {
            return true
        }
        return false
    }

    /// Cancel, and what `action` holds after it.
    private func buttons(@ViewBuilder _ action: () -> some View) -> some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
            action()
        }
        .padding(.top, 4)
    }
}

/// What goes there and to which project, then what he should know before.
private struct WhereTimeGoes: View {
    @Bindable var choice: TimeCopyChoice
    let writesTime: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("""
            From today on its time goes there a few seconds after you worked, with the notes of its entries: each \
            ticket and each own task as a task with its title, a ticket with its link, and the rest as time without \
            a task. The note of a meeting is its title in the calendar.
            """)
            if let site = choice.siteOfTime {
                Text("Tasks sends it on to \(site), so Time review no longer does.")
            } else if choice.project.trackerAccount != nil {
                Text("What goes to its own tracker does not change.")
            }
        }
        .foregroundStyle(Color.muted)
        .fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 0) {
            ProjectThereLines(
                project: choice.project, scopes: choice.scopes, canMakeScope: choice.canMakeScope,
                scope: $choice.scope, isPrivate: $choice.isPrivate, isLast: true,
            )
        }
        .background(Color.sunken, in: .rect(cornerRadius: 8))
        if choice.mayShowTitles {
            TitlesMayShow()
        }
        if !writesTime {
            Text("Nothing goes while “Write time by itself” is off, in Trackers.")
                .foregroundStyle(Color.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// That others may read a project's titles, likely a company's, in an open project of the Tasks app.
private struct TitlesMayShow: View {
    var body: some View {
        Text("Agents in other projects can read these titles and notes there, unless that project is private.")
            .foregroundStyle(Color.warn)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
/// The choice for the sample's Web shop into the sample Tasks app, or `nil` without the sample.
@MainActor
private func previewChoice() throws -> TimeCopyChoice? {
    guard let context = ModelContainer.sample?.mainContext,
          let project = try context.fetch(FetchDescriptor<Project>()).first(where: { $0.name == "Web shop" })
    else { return nil }
    let connections = TrackerConnections.sample
    let account = try connections.roster(context).connectTasksApp(at: SampleData.tasksAppAddress, scopes: [])
    return connections.choice(forTimeOf: project, into: account, in: context)
}

#Preview("Where to") {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    if let choice = try? previewChoice() {
        TimeCopySheet(choice: choice, writesTime: false) {}
    }
}
#endif
