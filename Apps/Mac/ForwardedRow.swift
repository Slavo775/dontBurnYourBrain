import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

// Time of a project that the Tasks app sends to the project's own tracker,
// so Time review only says so. The rules are in ``DontBurnCore/TimeForwarding``.

extension TimeForward {
    /// The row's state, short enough for two lines in its column.
    var label: String {
        switch self {
        case let .sends(site): String(localized: "Tasks sends this to \(site)")
        case .waits: String(localized: "Waits, Tasks gives no answer")
        case let .startsLater(day):
            String(localized: "Not in Tasks, before \(day.formatted(.dateTime.day().month(.abbreviated)))")
        }
    }

    /// The same as a whole sentence, for the pointer and for VoiceOver.
    var sentence: String {
        switch self {
        case .sends: label
        case .waits: TimeReview.Forwards.waitSentence
        case let .startsLater(day):
            String(localized: """
            Tasks has this project's time only from \(day.formatted(.dateTime.day().month(.wide))) on. \
            The CSV export brings earlier days there.
            """)
        }
    }

    /// Whether the time is, or soon will be, in the timesheet there.
    var isInTimesheet: Bool {
        switch self {
        case .sends, .waits: true
        case .startsLater: false
        }
    }
}

extension TimeReview.Forwards {
    fileprivate static var waitSentence: String {
        String(localized: "Tasks gives no answer. It was sending this time, so it waits. Open Tasks, and it goes on.")
    }

    /// What the footer's button says while nothing waits for his click.
    var buttonTitle: String {
        if waits {
            String(localized: "Waits for Tasks")
        } else if sends, isAll, !startsLater {
            String(localized: "Tasks sends this")
        } else if sends {
            String(localized: "Tasks sends the rest")
        } else {
            String(localized: "Nothing to send")
        }
    }

    /// What the footer says of these rows, after what it says of the others.
    var sentences: [String] {
        var sentences: [String] = []
        if startsLater {
            sentences.append(String(localized: """
            Tasks has this time only from the day in its row on. The CSV export brings earlier days there.
            """))
        }
        if waits {
            sentences.append(Self.waitSentence)
        } else if sends {
            sentences.append(isAll && !startsLater
                ? String(localized: "Tasks sends this time, so nothing goes from here.")
                : String(localized: "Tasks sends the rest."))
        }
        return sentences
    }
}

/// What a row that the Tasks app sends shows in place of its hours: who
/// sends it, and the way to take accepted time off it.
struct ForwardedState: View {
    let row: TimeReview.Row
    let forward: TimeForward
    let context: ModelContext

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ReviewState(state: .forwarded(forward), isLeftToApp: false)
                .lineLimit(2)
                .truncationMode(.middle)
                .help(Text(verbatim: forward.sentence))
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(Text(verbatim: forward.sentence))
            if row.proposed != nil {
                ClearProposedButton(row: row, context: context)
            }
        }
    }
}

/// Opens the timesheet of the Tasks app, from which he sends the time. Not
/// there while that app is missing or does not know the address.
struct OpenTimesheetButton: View {
    @Environment(OtherTools.self) private var tools: OtherTools?

    var body: some View {
        if let tools, let timesheet = tools.timesheet {
            Button { tools.open(.tasks, at: timesheet) } label: {
                Text("Open the timesheet in Tasks")
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tint)
        }
    }
}

extension TrackerConnections {
    /// Asks the trackers that also take projects' time where they send it, see ``DontBurnCore/TimeForwarding``.
    func askForwarding(in context: ModelContext) async {
        do {
            try await timeForwarding.ask(in: context) { try tracker(for: $0, in: context) }
        } catch {
            Logger.app("review").error("Could not ask who sends the time: \(error.localizedDescription)")
        }
    }
}

extension View {
    /// Gives the window's pages `trackers` and the owner's other `tools`, and
    /// asks the trackers who sends the time of the projects in `context` as
    /// the window opens and as the app becomes active, since he may have
    /// changed that in the Tasks app.
    func windowTrackers(_ trackers: TrackerConnections?, _ tools: OtherTools?, in context: ModelContext?) -> some View {
        modifier(WindowTrackers(trackers: trackers, tools: tools, context: context))
    }
}

private struct WindowTrackers: ViewModifier {
    let trackers: TrackerConnections?
    let tools: OtherTools?
    let context: ModelContext?

    func body(content: Content) -> some View {
        content
            .environment(\.trackers, trackers)
            .environment(tools)
            .task { await ask() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await ask() }
            }
    }

    private func ask() async {
        guard let trackers, let context else { return }
        await trackers.askForwarding(in: context)
    }
}

#if DEBUG
/// The sample's review day as the Tasks app sends it: all of it, or only
/// Acme's with `isMixed`, to `site`, or waiting for its answer.
private struct ForwardedPreview: View {
    var site = "acme.atlassian.net"
    var isMixed = false
    var waits = false
    var isNarrow = false

    @State private var container = ModelContainer.sample
    @State private var tools = OtherTools()

    var body: some View {
        ScrollView {
            if let context = container?.mainContext, let review = review(in: context) {
                VStack(alignment: .leading, spacing: 0) {
                    ReviewColumns.header(isNarrow: isNarrow)
                    ForEach(review.workspaces) { workspace in
                        ForEach(workspace.projects.flatMap(\.rows)) { row in
                            Color.line.frame(height: 1)
                            ReviewRow(
                                row: row, title: row.issue?.title, workspace: workspace.workspace, refusal: nil,
                                isNarrow: isNarrow, context: context, drafts: CommentDrafts(savingIn: context),
                                chooseIssue: {},
                            )
                        }
                    }
                    ReviewFooter(review: review, work: nil, isNarrow: isNarrow) {}
                }
                .padding(28)
            }
        }
        .environment(tools)
        .onAppear { tools.look() }
        .frame(width: isNarrow ? 391 : 690, height: 620)
    }

    /// A day on which nothing was sent yet, or `nil` when the sample can't be read.
    private func review(in context: ModelContext) -> TimeReview? {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        var isFirst = true
        return try? TimeReview(
            day: now, in: context, now: now, calendar: .current, keepsTime: { _ in true },
            forward: { _, _ in
                defer { isFirst = false }
                guard !isMixed || isFirst else { return nil }
                return waits ? .waits : .sends(site: site)
            },
        )
    }
}

#Preview("Only Tasks") { ForwardedPreview() }
#Preview("Only Tasks, narrow") { ForwardedPreview(isNarrow: true) }
#Preview("Mixed") { ForwardedPreview(isMixed: true) }
#Preview("Mixed, narrow") { ForwardedPreview(isMixed: true, isNarrow: true) }
#Preview("Waiting") { ForwardedPreview(waits: true) }
#Preview("Waiting, narrow") { ForwardedPreview(waits: true, isNarrow: true) }
#Preview("Long host") { ForwardedPreview(site: "acme-web-shop-and-warehouse-operations.atlassian.net", isNarrow: true) }
#endif
