import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// Time review: a day's tracked time per issue, for the trackers that keep
/// time, rounded by each workspace's rule. Each row takes his hours, his
/// comment and another issue, or is left out. The footer's button sends the
/// day, only after a sheet that lists each step and its site, through
/// ``DontBurnCore/WorklogSender``.
///
/// It opens on today, and goes back with previous, next and a picker, never
/// past today. Opened from a day, it opens on that day with "Back to" it,
/// and from an entry's "Log to KEY…" with that entry's row alone, so Send
/// sends only that row, until "Show the whole day" or another day. The
/// rules live in ``DontBurnCore/TimeReview``. Each opening looks up the
/// titles the rows lack, and so does each day shown after it, through
/// ``DontBurnCore/IssueTitles``. The look is the
/// prototype's review screen: a header row, one row per issue with a line
/// above it, and the totals under the last row.
struct TimeReviewView: View {
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void
    /// The day view it was opened from, which "Back to" returns to, or `nil`
    /// when the sidebar opened it.
    let back: (day: Date, go: () -> Void)?

    @Environment(\.trackers) private var trackers
    @State private var day: Date
    /// The one row shown and sent, as an entry's "Log to KEY…" asked, or
    /// `nil` for the whole day.
    @State private var narrowing: TimeReview.RowID?
    /// The row whose issue is being chosen, with its picker, or `nil`.
    @State private var picking: Picking?
    /// Why a row's issue was not changed, by row, on the day shown.
    @State private var refusals: [TimeReview.RowID: String] = [:]
    /// The latest save of the store, so a change shows at once.
    @State private var savedAt = Date.now
    /// The steps the sheet asks him to confirm, or `nil` while it is closed.
    @State private var confirming: Confirming?

    /// The review of the day that holds `day`, or of today, narrowed to the
    /// row `narrowedTo` or whole with `nil`, with `back` to the day view it
    /// was opened from, or none.
    init(
        context: ModelContext, fixedTime: Date?, day: Date? = nil, narrowedTo row: TimeReview.RowID? = nil,
        back: (day: Date, go: () -> Void)? = nil, onChange: @escaping () -> Void,
    ) {
        self.context = context
        self.fixedTime = fixedTime
        self.onChange = onChange
        self.back = back
        _day = State(initialValue: Calendar.current.startOfDay(for: day ?? fixedTime ?? .now))
        _narrowing = State(initialValue: row)
    }

    var body: some View {
        let saved = savedAt
        let now = fixedTime ?? .now
        // The store's sender's, which outlives this view, so a send still running holds the button off.
        let work = sender()?.work
        // Every second, so today's running entry counts up.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            content(now: fixedTime ?? timeline.date, savedAt: saved, work: work)
        }
        // Above the rows, since the toolbar has no room left at the window's narrowest.
        .safeAreaInset(edge: .top, spacing: 0) {
            ReviewOpeningBar(back: back, isNarrowed: narrowing != nil) {
                narrowing = nil
            }
        }
        // ⌘[ from a row's field. "Back to"'s shortcut is matched only in AppKit's pass for
        // shortcuts, which a key can skip, as in an app that is not active. The key then goes
        // to the field, whose editor ends it there. A sheet is a window of its own, so it never
        // comes here.
        .onKeyPress(KeyEquivalent("["), phases: .down) { press in
            guard press.modifiers == .command, let back else { return .ignored }
            back.go()
            return .handled
        }
        // Rows of another day are other rows, so nothing half typed in one
        // shows in the row with the same issue on the next day.
        .id(day)
        .onChange(of: day) {
            refusals = [:]
            // Another day has another row on the issue, or none.
            narrowing = nil
            // With the trackers this opening made.
            lookUpTitles()
        }
        .navigationTitle("Time review")
        .navigationSubtitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .toolbar {
            // The prototype's subtitle at the right of the header, as plain text.
            ToolbarItem {
                Text("Rounding and breaks follow each workspace")
                    .foregroundStyle(Color.muted)
                    .fixedSize()
                    .padding(.trailing, 8)
            }
            .sharedBackgroundVisibility(.hidden)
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
            IssuePickerView(
                picker: picking.picker, close: closePicker, take: { take($0, for: picking.row) },
                isForSession: false,
            )
            .issuePickerKeys(picking.picker, close: closePicker, take: { take($0, for: picking.row) })
            .padding(22)
            .frame(width: 440, height: 420)
        }
        .sheet(item: $confirming) { confirming in
            SendSheet(steps: confirming.steps, cancel: { self.confirming = nil }, send: { send(confirming.steps) })
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
        // Outside `.id(day)`, so another day is no new opening.
        .onAppear {
            titles?.beginOpening()
            lookUpTitles()
        }
    }

    /// The titles the rows' tracker accounts give, or `nil` without trackers.
    private var titles: IssueTitles? {
        trackers?.issueTitles(in: context)
    }

    /// Looks up the titles the rows of the day shown lack.
    private func lookUpTitles() {
        guard let titles, let review = review(at: fixedTime ?? .now) else { return }
        titles.lookUp(review.rows)
    }

    /// The day's rows and totals as the store stood at `savedAt`, only the
    /// row of ``narrowing`` while it is set, and the footer's button as
    /// `work` leaves it, which sends only the rows shown.
    @ViewBuilder
    private func content(now: Date, savedAt _: Date, work: ReviewWork?) -> some View {
        // A failed read shows a note instead of the rows; the log has the reason.
        if let review = review(at: now).map({ review in narrowing.map(review.narrowed(to:)) ?? review }) {
            if review.workspaces.isEmpty {
                ContentUnavailableView(
                    "Nothing to review",
                    systemImage: "checkmark",
                    // Narrowed, the row is gone, and "Show the whole day" above shows the others.
                    description: narrowing == nil
                        ? Text("No time on this day went to a project whose tracker keeps time.") : nil,
                )
            } else {
                // The prototype's main area: 24 pt above, 28 pt at the sides and below.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ReviewColumns.header
                        ForEach(review.workspaces) { workspace in
                            ForEach(workspace.projects) { project in
                                ProjectHeading(workspace: workspace.workspace, project: project.project)
                                ForEach(project.rows) { row in
                                    Color.line.frame(height: 1)
                                    ReviewRow(
                                        row: row, title: titles?.title(of: row) ?? row.issue?.title,
                                        workspace: workspace.workspace, refusal: refusals[row.id],
                                        meetings: row.meetings, context: context,
                                    ) {
                                        openPicker(for: row)
                                    }
                                }
                            }
                        }
                        ReviewFooter(review: review, work: work) {
                            prepare(review)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 28)
                }
            }
        } else {
            ContentUnavailableView("The review could not be read", systemImage: "exclamationmark.triangle")
        }
    }

    /// The day's review at `now`, or `nil` once the reason it could not be read is logged.
    private func review(at now: Date) -> TimeReview? {
        do {
            return try TimeReview(
                day: day, in: context, now: now, calendar: .current,
                keepsTime: { trackers?.keepsTime($0) == true },
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not read a day's review: \(error.localizedDescription)")
            return nil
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
        case .heading, .loading, .failed, .noMatch, .noIssues, .newTask:
            break
        }
    }

    /// Links `row`'s entries to `issue`, or says why not under the row.
    private func relink(_ row: TimeReview.Row, to issue: Issue?) {
        picking = nil
        do {
            try row.relink(to: issue, in: context, at: fixedTime ?? .now)
            refusals[row.id] = nil
            // The row shown alone moves to its new issue, and stays the one shown.
            if narrowing == row.id {
                narrowing = row.id.relinked(to: issue)
            }
            onChange()
        } catch EntryChangeError.runningBlock {
            // The entry sheet's sentence speaks of a note, which the review has none of.
            refusals[row.id] = String(
                localized: "This time includes a block that is still running. Change its issue after the block ends.",
            )
        } catch TimeReviewError.inTracker {
            // Says how: unticking and sending removes the worklog, then the issue can change.
            refusals[row.id] = String(
                localized: "This time is in the tracker. Untick the row and send to remove it, then change the issue.",
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not change a row's issue: \(error.localizedDescription)")
            refusals[row.id] = String(localized: "The issue could not be changed.")
        }
    }

    // MARK: - Sending

    /// The store's one sender of the day's worklogs, through the trackers'
    /// connections, or `nil` without them.
    private func sender() -> WorklogSender? {
        trackers?.worklogSender(in: context)
    }

    /// Asks the trackers what the sheet needs for `review`'s day, then shows
    /// the sheet. When nothing is left to send, each row says why.
    private func prepare(_ review: TimeReview) {
        guard let sender = sender(), sender.work == nil else { return }
        // A refusal answered an earlier relink. From here each row's state
        // speaks, so a failure's reason is never hidden behind it.
        refusals = [:]
        // A button starts it, so it is a task of its own. It only reads, and
        // what it learns is saved row by row.
        Task {
            do {
                let steps = try await sender.prepare(review)
                confirming = steps.isEmpty ? nil : Confirming(steps: steps)
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                    .error("Could not get the day ready to send: \(error.localizedDescription)")
            }
        }
    }

    /// Sends `steps`, which he confirmed, one at a time.
    private func send(_ steps: [WorklogStep]) {
        confirming = nil
        guard let sender = sender() else { return }
        // Not the view's task, which a closed window would cancel: once he
        // confirmed, the steps go out, and each result is kept as it comes.
        Task {
            do {
                try await sender.send(steps) { fixedTime ?? .now }
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                    .info("Sent \(steps.count) worklog steps")
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                    .error("Could not keep what was sent: \(error.localizedDescription)")
            }
            onChange()
        }
    }
}

/// The steps he is asked to confirm.
private struct Confirming: Identifiable {
    let id = UUID()
    let steps: [WorklogStep]
}

/// The row whose issue is being chosen, and its picker.
private struct Picking: Identifiable {
    let row: TimeReview.Row
    let picker: IssuePicker

    var id: TimeReview.RowID {
        row.id
    }
}

/// The prototype's review columns: the switch, the task, the tracked time,
/// what goes to the tracker, and the comment. The task and the comment share
/// what is left of the width.
enum ReviewColumns {
    static let spacing: CGFloat = 16
    static let check: CGFloat = 20
    static let tracked: CGFloat = 96
    static let toTracker: CGFloat = 170

    static var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: spacing) {
            Color.clear.frame(width: check, height: 1)
            Text("Task").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text("Tracked").frame(width: tracked, alignment: .trailing)
            Text("Goes to the tracker").frame(width: toTracker, alignment: .leading)
            Text("Comment for the tracker").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        // Two lines rather than cut, while the window is narrower than the prototype's.
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.muted)
        .padding(.bottom, 6)
        .frame(minHeight: 30, alignment: .bottom)
        // Each row's controls and numbers name what they are.
        .accessibilityHidden(true)
    }
}

/// A project's rows start under its workspace's and its own name, in the
/// prototype's style for a group in a list. Proposed uses it too.
struct ProjectHeading: View {
    let workspace: Workspace
    let project: Project

    var body: some View {
        Text("\(workspace.name.shownName) · \(project.name.shownName)")
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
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
