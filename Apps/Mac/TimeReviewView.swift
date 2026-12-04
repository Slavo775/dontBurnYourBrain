import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// Time review: a day's tracked time per issue, for the trackers that keep
/// time, rounded by each workspace's rule. Each row takes his hours, his
/// comment and another issue, or is left out. Nothing is sent from here yet.
///
/// It opens on today, and goes back with previous, next and a picker, never
/// past today. The rules live in ``DontBurnCore/TimeReview``.
struct TimeReviewView: View {
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void

    @Environment(\.trackers) private var trackers
    @State private var day: Date
    /// The row whose issue is being chosen, with its picker, or `nil`.
    @State private var picking: Picking?
    /// Why a row's issue was not changed, by row.
    @State private var refusals: [TimeReview.RowID: String] = [:]
    /// The latest save of the store, so a change shows at once.
    @State private var savedAt = Date.now

    init(context: ModelContext, fixedTime: Date?, onChange: @escaping () -> Void) {
        self.context = context
        self.fixedTime = fixedTime
        self.onChange = onChange
        _day = State(initialValue: Calendar.current.startOfDay(for: fixedTime ?? .now))
    }

    var body: some View {
        let saved = savedAt
        let now = fixedTime ?? .now
        // Every second, so today's running entry counts up.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            content(now: fixedTime ?? timeline.date, savedAt: saved)
        }
        .navigationTitle("Time review")
        .navigationSubtitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .toolbar {
            ToolbarItemGroup {
                Button("Previous day", systemImage: "chevron.left") {
                    day = DayLog.day(before: day, calendar: .current)
                }
                DatePicker(
                    "Day",
                    selection: Binding(get: { day }, set: { day = Calendar.current.startOfDay(for: $0) }),
                    in: ...now,
                    displayedComponents: .date,
                )
                .labelsHidden()
                Button("Next day", systemImage: "chevron.right") {
                    if let next = TimeReview.day(after: day, now: now, calendar: .current) {
                        day = next
                    }
                }
                .disabled(TimeReview.day(after: day, now: now, calendar: .current) == nil)
            }
        }
        .sheet(item: $picking) { picking in
            IssuePickerView(picker: picking.picker, close: closePicker, take: { take($0, for: picking.row) })
                .issuePickerKeys(picking.picker, close: closePicker, take: { take($0, for: picking.row) })
                .padding(22)
                .frame(width: 440, height: 420)
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
    }

    /// The day's rows and totals as the store stood at `savedAt`.
    @ViewBuilder
    private func content(now: Date, savedAt _: Date) -> some View {
        // A failed read shows a note instead of the rows; the log has the reason.
        if let review = try? TimeReview(
            day: day, in: context, now: now, calendar: .current,
            keepsTime: { trackers?.keepsTime($0, in: context) == true },
        ) {
            if review.workspaces.isEmpty {
                ContentUnavailableView(
                    "Nothing to review",
                    systemImage: "checkmark.circle",
                    description: Text("No time on this day went to a project whose tracker keeps time."),
                )
            } else {
                List {
                    ForEach(review.workspaces) { workspace in
                        Section {
                            ForEach(workspace.projects) { project in
                                Text(project.project.name.shownName)
                                    .font(.headline)
                                ForEach(project.rows) { row in
                                    ReviewRow(row: row, refusal: refusals[row.id], context: context) {
                                        openPicker(for: row)
                                    }
                                }
                            }
                        } header: {
                            WorkspaceName(workspace: workspace.workspace)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    let tracked = MenuBarLabel.hoursAndMinutes(review.tracked)
                    let toSend = MenuBarLabel.hoursAndMinutes(review.toSend)
                    Text("Tracked \(tracked), to send \(toSend)")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
        } else {
            ContentUnavailableView("The review could not be read", systemImage: "exclamationmark.triangle")
        }
    }

    /// Opens the issue picker for `row`, with its project's tracker and the
    /// issues the project's entries named lately.
    private func openPicker(for row: TimeReview.Row) {
        let project = row.project
        let tracker = project.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project.trackerScope, in: context)
        }
        picking = Picking(row: row, picker: IssuePicker(
            title: project.name.shownName, current: row.issue, earlier: project.recentIssues(), tracker: tracker,
            clock: ContinuousClock(),
        ))
    }

    private func closePicker() {
        picking = nil
    }

    /// Does what `choice` of the picker offers for `row`: opens the current
    /// issue's address, or links the row to the chosen issue or to none.
    private func take(_ choice: IssuePicker.Row, for row: TimeReview.Row) {
        switch choice {
        case let .open(_, address):
            // Only an `https` address, and only because the owner asked.
            NSWorkspace.shared.open(address)
        case .takeOff:
            relink(row, to: nil)
        case let .use(issue), let .issue(issue):
            relink(row, to: issue)
        case .heading, .loading, .failed, .noMatch, .noIssues:
            break
        }
    }

    /// Links `row`'s entries to `issue`, or says why not under the row.
    private func relink(_ row: TimeReview.Row, to issue: Issue?) {
        picking = nil
        do {
            try row.relink(to: issue, in: context, at: fixedTime ?? .now)
            refusals[row.id] = nil
            onChange()
        } catch let error as EntryChangeError {
            refusals[row.id] = error.sentence
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not change a row's issue: \(error.localizedDescription)")
            refusals[row.id] = String(localized: "The issue could not be changed.")
        }
    }
}

/// The row whose issue is being chosen, and its picker.
private struct Picking: Identifiable {
    let row: TimeReview.Row
    let picker: IssuePicker

    var id: TimeReview.RowID {
        row.id
    }
}

/// One row: the switch, the issue, the tracked time, what goes to the
/// tracker and the comment. A row without an issue offers only to choose one.
private struct ReviewRow: View {
    let row: TimeReview.Row
    /// Why its issue was not changed, or `nil`.
    let refusal: String?
    let context: ModelContext
    let chooseIssue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                issue
                    .frame(width: 220, alignment: .leading)
                tracked
                    .frame(width: 110, alignment: .trailing)
                if row.issue != nil {
                    toTracker
                    TextField("Comment", text: comment, prompt: Text("Comment for the tracker"))
                } else {
                    Button("Choose an issue", action: chooseIssue)
                    Text("Stays out until you choose an issue.")
                        .foregroundStyle(Color.muted)
                }
            }
            if let refusal {
                Text(refusal)
                    .foregroundStyle(Color.bad)
            }
        }
        .padding(.vertical, 4)
    }

    /// The switch, the issue's key, which opens the picker, and its title.
    @ViewBuilder
    private var issue: some View {
        if let issue = row.issue {
            HStack(alignment: .firstTextBaseline) {
                Toggle(isOn: Binding(get: { !row.isLeftOut }, set: { isIncluded in
                    save { try row.keep(isLeftOut: !isIncluded, in: context) }
                })) {
                    Text("Include \(issue.key)")
                }
                .toggleStyle(.checkbox)
                .labelsHidden()
                VStack(alignment: .leading) {
                    Button(issue.key, action: chooseIssue)
                        .buttonStyle(.link)
                        .help("Change the issue")
                    Text(issue.title)
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                }
            }
        } else {
            Text("No issue")
        }
    }

    /// His comment, kept as he types and cut to what the tracker takes.
    private var comment: Binding<String> {
        Binding(get: { row.comment }, set: { text in save { try row.keep(comment: text, in: context) } })
    }

    /// The tracked time, and its part in breaks.
    private var tracked: some View {
        VStack(alignment: .trailing) {
            Text(MenuBarLabel.hoursAndMinutes(row.time.tracked))
            if row.time.breaks > 0 {
                Text("\(MenuBarLabel.hoursAndMinutes(row.time.breaks)) in breaks")
                    .foregroundStyle(Color.muted)
            } else {
                Text("no breaks")
                    .foregroundStyle(Color.muted)
            }
        }
        .monospacedDigit()
    }

    /// What goes to the tracker, with − and +, its difference from the
    /// tracked time, and the row's state.
    private var toTracker: some View {
        HStack(spacing: 6) {
            Button("Less time", systemImage: "minus") {
                save { try row.keep(row.stepped(-1), in: context) }
            }
            .disabled(row.stepped(-1) == row.toTracker)
            HoursField(time: row.toTracker) { time in
                save { try row.keep(time, in: context) }
            }
            Button("More time", systemImage: "plus") {
                save { try row.keep(row.stepped(1), in: context) }
            }
            .disabled(row.stepped(1) == row.toTracker)
            if row.difference != 0 {
                let sign = row.difference < 0 ? "−" : "+"
                Text(verbatim: "\(sign)\(MenuBarLabel.hoursAndMinutes(abs(row.difference)))")
                    .foregroundStyle(Color.muted)
                    .monospacedDigit()
            }
            (row.isLeftOut ? Text("left out") : Text("to send"))
                .foregroundStyle(row.isLeftOut ? Color.muted : Color.warn)
        }
        .labelStyle(.iconOnly)
    }

    /// Runs `change`, which saves, and logs why it failed.
    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not keep a change to a row: \(error.localizedDescription)")
        }
    }
}

/// What goes to the tracker, typed as `h:mm`. Anything else goes back to
/// the number before.
private struct HoursField: View {
    let time: TimeInterval
    let keep: (TimeInterval) -> Void

    /// What is typed, or `nil` while it shows `time`.
    @State private var typed: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            "Goes to the tracker",
            text: Binding(get: { typed ?? MenuBarLabel.hoursAndMinutes(time) }, set: { typed = $0 }),
        )
        .labelsHidden()
        .monospacedDigit()
        .frame(width: 56)
        .focused($isFocused)
        .onSubmit(commit)
        .onChange(of: isFocused) {
            if !isFocused {
                commit()
            }
        }
    }

    private func commit() {
        if let typed, let time = TimeReview.time(typed: typed) {
            keep(time)
        }
        typed = nil
    }
}

#Preview {
    if let container = ModelContainer.sample {
        TimeReviewView(
            context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), onChange: {},
        )
        .environment(\.trackers, .sample)
        .frame(width: 900, height: 400)
    }
}
