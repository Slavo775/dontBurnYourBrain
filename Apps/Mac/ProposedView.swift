import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The Sessions tab's switch for proposals, and his own time per proposal.
struct ProposalSection: View {
    @Bindable var settings: ProposalSettings

    var body: some View {
        Section {
            Toggle("Propose the time agents worked on", isOn: $settings.isOn)
                // Named by hand, as the other switches are, so VoiceOver reads it.
                .accessibilityLabel("Propose the time agents worked on")
            Stepper(value: $settings.ownMinutes, in: ProposedTime.ownMinutesRange, step: 5) {
                Text("Your own time per proposal: \(settings.ownMinutes) min")
                    // The form dims only the arrows of a disabled stepper, so the words dim by hand.
                    .foregroundStyle(settings.isOn ? .primary : .secondary)
            }
            .accessibilityLabel("Your own time per proposal, in minutes")
            .accessibilityValue(Text(settings.ownMinutes, format: .number))
            .disabled(!settings.isOn)
        } header: {
            Text("Proposed time")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("For projects whose tracker keeps time, or that use own tasks.")
                Text("The window lists what agents worked on, plus your time.")
                Text("Nothing goes to a tracker until you accept it and send it from Time review.")
            }
            .foregroundStyle(.secondary)
        }
    }
}

/// Proposed: what the agents worked on in the last 14 days, one row per
/// project, issue and day, and per own task or summary of the time without
/// an issue, with the agent's time, his own, their rounded total, and a
/// block's time on the issue beside it, and under each day its meetings that
/// are over and not added, see ``DontBurnCore/ProposedMeetings``. Accept on
/// a proposal puts the total into that day's Time review, which sends it, or
/// onto its own task, and under a summary asks where first, see
/// ``ProposalChoiceSheet``. On a meeting it opens the form "Add as meeting",
/// exactly as the day view does, through ``MeetingDesk``. Dismiss drops
/// either for good.
///
/// The rules live in ``DontBurnCore/ProposedTime`` and
/// ``DontBurnCore/ProposedMeetings``. The look follows Time review's: project
/// headings, then one row per issue with a line above it, and the day's
/// meetings under a heading drawn as a project's. Each opening looks up the
/// titles the proposals lack, through ``DontBurnCore/IssueTitles``.
struct ProposedView: View {
    let context: ModelContext
    let monitor: SessionMonitor
    let fixedTime: Date?
    /// Whether the agents' time shows, by today's rule for Proposed: the
    /// proposals are on, and the hook brought agent time that could be
    /// proposed, see ``DontBurnCore/ProposedTime/isOffered(log:in:now:calendar:keepsTime:)``.
    /// Otherwise only the meetings show.
    var showsAgentTime = true
    /// The days whose meetings it offers, see ``ProposedMeetingDays``, or
    /// none without a calendar.
    var meetingDays: [MeetingDay] = []
    let onChange: () -> Void

    @Environment(\.trackers) var trackers
    /// Whose choices name each meeting's issue, or `nil` without a calendar.
    @Environment(CalendarConnection.self) var calendars: CalendarConnection?
    /// The latest save of the store, so an accepted proposal or meeting leaves at once.
    @State private var savedAt = Date.now
    /// The proposal under a summary whose Accept asks where the time goes, or `nil`.
    @State private var choosing: ProposedTime.Proposal?
    /// Whether the rows are narrower than ``ProposalColumns/wideFrom``, so each takes two lines.
    @State private var isNarrow = false

    var body: some View {
        let saved = savedAt
        content(now: fixedTime ?? .now, savedAt: saved)
            // Keeps the smallest window at 601 pt with the 210 pt sidebar, as Today and History do.
            .frame(minWidth: 391)
            .navigationTitle("Proposed")
            .navigationSubtitle("The last \(AgentTimeLog.keepingDays) days")
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
                savedAt = .now
            }
            .onAppear(perform: lookUpTitles)
            // Accept on a meeting asks as "Add as meeting" in the day view does.
            .modifier(MeetingDesk(context: context, fixedTime: fixedTime, onChange: onChange))
            .sheet(item: $choosing) { proposal in
                ProposalChoiceSheet(
                    proposal: proposal, context: context,
                    accepted: {
                        choosing = nil
                        close(proposal)
                    },
                    cancel: { choosing = nil },
                )
                // Fresh fields for each proposal, never the last one's.
                .id(proposal.id)
            }
    }

    /// The titles the proposals' tracker accounts give, or `nil` without trackers.
    private var titles: IssueTitles? {
        trackers?.issueTitles(in: context)
    }

    /// Starts an opening, and looks up the titles the proposals lack.
    private func lookUpTitles() {
        guard showsAgentTime, let titles, let proposed = proposed(at: fixedTime ?? .now) else { return }
        titles.beginOpening()
        titles.lookUp(proposed.proposals)
    }

    /// The proposals and meetings as the store stood at `savedAt` and the
    /// agents' time stands now, by day, newest first.
    @ViewBuilder
    private func content(now: Date, savedAt _: Date) -> some View {
        // A failed read shows a note instead of the rows; the log has the reason.
        if let agentDays = showsAgentTime ? proposed(at: now)?.days : [] {
            let offered = meetings(at: now)
            if agentDays.isEmpty, offered.isEmpty {
                ContentUnavailableView(
                    "Nothing proposed",
                    systemImage: "sparkles",
                    description: Text(
                        "Time agents work in a project whose tracker keeps time, or that uses own tasks, shows here.",
                    ),
                )
            } else {
                // Time review's main area: 24 pt above, 28 pt at the sides and below.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !agentDays.isEmpty {
                            ProposalColumns.header(isNarrow: isNarrow)
                        }
                        ForEach(Set(agentDays.map(\.day) + offered.map(\.day)).sorted(by: >), id: \.self) { day in
                            Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                                .font(.headline)
                                .padding(.top, 18)
                                .accessibilityAddTraits(.isHeader)
                            if let agents = agentDays.first(where: { $0.day == day }) {
                                agentRows(agents)
                            }
                            if let meetings = offered.first(where: { $0.day == day }) {
                                meetingRows(meetings, isNarrow: isNarrow)
                            }
                        }
                    }
                    .onGeometryChange(for: Bool.self) { $0.size.width < ProposalColumns.wideFrom } action: {
                        isNarrow = $0
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 28)
                }
            }
        } else {
            ContentUnavailableView("The proposals could not be read", systemImage: "exclamationmark.triangle")
        }
    }

    /// The agents' proposals of `day`, under their project headings.
    private func agentRows(_ day: ProposedTime.Day) -> some View {
        ForEach(day.projects) { project in
            ProjectHeading(workspace: project.workspace, project: project.project)
            ForEach(project.proposals) { proposal in
                Color.line.frame(height: 1)
                ProposalRow(
                    proposal: proposal,
                    title: titles?.title(of: proposal) ?? proposal.issueTitle,
                    workspace: project.workspace,
                    isNarrow: isNarrow,
                    accept: {
                        switch proposal.acceptStep {
                        case .store: accept(proposal)
                        case .ask, .pickIssue: choosing = proposal
                        }
                    },
                    dismiss: { monitor.close(proposal) },
                )
            }
        }
    }

    /// The open proposals at `now`, or `nil` once the reason they could not be read is logged.
    private func proposed(at now: Date) -> ProposedTime? {
        do {
            return try ProposedTime(
                log: monitor.agentTime, ownMinutes: monitor.proposals.ownMinutes, in: context, now: now,
                calendar: .current,
                keepsTime: { trackers?.keepsTime($0) == true },
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not read the proposals: \(error.localizedDescription)")
            return nil
        }
    }

    /// Puts `proposal` into its day's Time review, or onto its own task, then closes it.
    private func accept(_ proposal: ProposedTime.Proposal) {
        do {
            try proposal.accept(in: context)
            close(proposal)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not accept a proposal: \(error.localizedDescription)")
        }
    }

    /// Closes `proposal`, whose time he accepted, for good.
    private func close(_ proposal: ProposedTime.Proposal) {
        monitor.close(proposal)
        onChange()
    }
}

/// The proposals' columns: the task, the agent's time, his own, the total,
/// a block's time on the issue, and the buttons. The numbers are narrow, so
/// the task keeps room for its title in the window's first size. A meeting's
/// row shares them: its title in the task's, its issue across the numbers'.
///
/// Narrower than ``wideFrom``, a row takes two lines: the name with the
/// buttons at the end of its line, then the numbers, or a meeting's issue,
/// at the end of the row, under the header's labels, in the Tasks list's
/// columns.
enum ProposalColumns {
    static let actions: CGFloat = 140
    /// What a meeting's title keeps in a narrow window, where its issue is cut first.
    static let meetingTitle: CGFloat = 120
    /// The rows' width from which every column fits on one line beside a
    /// task of ``meetingTitle``: 548 pt, a window of 814 pt with the sidebar.
    static let wideFrom: CGFloat = meetingTitle + numbers(isNarrow: false) + actions + 2 * ReviewColumns.spacing

    /// A number's column: 52 pt, or the Tasks list's 44 pt on a narrow row's own line.
    static func time(isNarrow: Bool) -> CGFloat {
        isNarrow ? TaskColumns.time : 52
    }

    /// The space between the numbers: Time review's 16 pt, or the Tasks list's 12 pt in a narrow row.
    static func spacing(isNarrow: Bool) -> CGFloat {
        isNarrow ? TaskColumns.spacing : ReviewColumns.spacing
    }

    /// The four numbers' columns with the space between them.
    static func numbers(isNarrow: Bool) -> CGFloat {
        4 * time(isNarrow: isNarrow) + 3 * spacing(isNarrow: isNarrow)
    }

    static func header(isNarrow: Bool) -> some View {
        let time = time(isNarrow: isNarrow)
        return HStack(alignment: .lastTextBaseline, spacing: spacing(isNarrow: isNarrow)) {
            Text("Task").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text("Agent").frame(width: time, alignment: .trailing)
            Text("You").frame(width: time, alignment: .trailing)
            Text("To log").frame(width: time, alignment: .trailing)
            Text("Block").frame(width: time, alignment: .trailing)
            // A narrow row's numbers end where the row ends, under these labels.
            if !isNarrow {
                Color.clear.frame(width: actions, height: 1)
            }
        }
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.muted)
        .padding(.bottom, 6)
        .frame(minHeight: 30, alignment: .bottom)
        // Each row names what its numbers are.
        .accessibilityHidden(true)
    }
}

extension TimeReview.Row {
    /// The row's tracked time as Time review shows it, or "proposed" for a
    /// row with only agent time he accepted.
    var shownTracked: String {
        proposed != nil && time.tracked == 0
            ? String(localized: "proposed")
            : MenuBarLabel.hoursAndMinutes(time.tracked)
    }

    /// What Time review shows under the row's tracked time, and what
    /// VoiceOver reads for it: the agent time he accepted, or the part in breaks.
    /// Under "proposed" itself, the hours alone, so the word is not said twice.
    var trackedNote: (shown: String, spoken: String) {
        if let proposed {
            let hours = MenuBarLabel.hoursAndMinutes(proposed)
            return (
                time.tracked == 0 ? hours : String(localized: "+\(hours) proposed"),
                String(localized: "\(spokenTime(proposed)) proposed"),
            )
        }
        guard time.breaks > 0 else { return (String(localized: "no breaks"), String(localized: "no breaks")) }
        return (
            String(localized: "\(MenuBarLabel.hoursAndMinutes(time.breaks)) in breaks"),
            String(localized: "\(spokenTime(time.breaks)) in breaks"),
        )
    }
}

/// Takes the agent time he accepted off a row of Time review.
struct ClearProposedButton: View {
    let row: TimeReview.Row
    let context: ModelContext

    var body: some View {
        Button {
            do {
                try row.clearProposed(in: context)
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                    .error("Could not clear a row's proposed time: \(error.localizedDescription)")
            }
        } label: {
            // Underlined in muted rather than the accent's blue, so the workspace keeps the one color.
            Text("Clear proposed time")
                .underline()
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(Color.muted)
        .accessibilityLabel(Text("Clear proposed time for \(row.issue?.key ?? "")"))
    }
}

/// A sample monitor with the sample agents' time at `now`, for the preview.
@MainActor
private func sampleMonitor(projects: [Project], now: Date) -> SessionMonitor {
    let monitor = SessionMonitor(sample: SessionStore())
    monitor.showSample(SessionScenario.list.agentTime(projects: projects, now: now))
    return monitor
}

#Preview {
    if let container = ModelContainer.sample {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        let projects = (try? container.mainContext.fetch(FetchDescriptor<Project>())) ?? []
        ProposedView(
            context: container.mainContext, monitor: sampleMonitor(projects: projects, now: now), fixedTime: now,
            meetingDays: sampleMeetingDays(in: container.mainContext, now: now), onChange: {},
        )
        .environment(\.trackers, .sample)
        .frame(width: 900, height: 400)
    }
}
