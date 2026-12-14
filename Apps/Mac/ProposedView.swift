import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The Sessions tab's switch for proposals, and his own time per issue.
struct ProposalSection: View {
    @Bindable var settings: ProposalSettings

    var body: some View {
        Section {
            Toggle("Propose the time agents worked on", isOn: $settings.isOn)
                // Named by hand, as the other switches are, so VoiceOver reads it.
                .accessibilityLabel("Propose the time agents worked on")
            Stepper(value: $settings.ownMinutes, in: ProposedTime.ownMinutesRange, step: 5) {
                Text("Your own time per issue: \(settings.ownMinutes) min")
                    // The form dims only the arrows of a disabled stepper, so the words dim by hand.
                    .foregroundStyle(settings.isOn ? .primary : .secondary)
            }
            .accessibilityLabel("Your own time per issue, in minutes")
            .accessibilityValue(Text(settings.ownMinutes, format: .number))
            .disabled(!settings.isOn)
        } header: {
            Text("Proposed time")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("For projects whose tracker keeps time. The window lists what agents worked on, plus your time.")
                Text("Nothing is logged until you accept it and send it from Time review.")
            }
            .foregroundStyle(.secondary)
        }
    }
}

/// Proposed: what the agents worked on in the last 14 days, one row per
/// project, issue and day, with the agent's time, his own, their rounded
/// total, and a block's time on the issue beside it, and under each day its
/// meetings that are over and not added, see ``DontBurnCore/ProposedMeetings``.
/// Accept on a proposal puts the total into that day's Time review, which
/// sends it, and on a meeting opens the form "Add as meeting", exactly as the
/// day view does, through ``MeetingDesk``. Dismiss drops either for good.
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
    /// proposals are on, a tracker keeps time and the hook brought agent
    /// time. Otherwise only the meetings show.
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

    var body: some View {
        let saved = savedAt
        content(now: fixedTime ?? .now, savedAt: saved)
            .navigationTitle("Proposed")
            .navigationSubtitle("The last \(AgentTimeLog.keepingDays) days")
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
                savedAt = .now
            }
            .onAppear(perform: lookUpTitles)
            // Accept on a meeting asks as "Add as meeting" in the day view does.
            .modifier(MeetingDesk(context: context, fixedTime: fixedTime, onChange: onChange))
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
                        "Time an agent works on an issue of a project whose tracker keeps time shows here.",
                    ),
                )
            } else {
                // Time review's main area: 24 pt above, 28 pt at the sides and below.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !agentDays.isEmpty {
                            ProposalColumns.header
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
                                meetingRows(meetings)
                            }
                        }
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
                    accept: { accept(proposal) }, dismiss: { monitor.close(proposal.id) },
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

    /// Puts `proposal` into its day's Time review, then closes it.
    private func accept(_ proposal: ProposedTime.Proposal) {
        do {
            try proposal.accept(in: context)
            monitor.close(proposal.id)
            onChange()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not accept a proposal: \(error.localizedDescription)")
        }
    }
}

/// The proposals' columns: the task, the agent's time, his own, the total,
/// a block's time on the issue, and the buttons. The numbers are narrow, so
/// the task keeps room for its title in the window's first size. A meeting's
/// row shares them: its title in the task's, its issue across the numbers'.
enum ProposalColumns {
    static let time: CGFloat = 52
    static let actions: CGFloat = 140
    /// The four numbers' columns with the space between them.
    static let numbers: CGFloat = 4 * time + 3 * ReviewColumns.spacing
    /// What a meeting's title keeps in a narrow window, where its issue is cut first.
    static let meetingTitle: CGFloat = 120

    static var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: ReviewColumns.spacing) {
            Text("Task").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text("Agent").frame(width: time, alignment: .trailing)
            Text("You").frame(width: time, alignment: .trailing)
            Text("To log").frame(width: time, alignment: .trailing)
            Text("Block").frame(width: time, alignment: .trailing)
            Color.clear.frame(width: actions, height: 1)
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

/// One proposal: the issue with its workspace's dot and title, the agent's
/// time, marked when a stretch was cut, his own time, the total, a block's
/// time on the issue, then Accept and Dismiss.
private struct ProposalRow: View {
    let proposal: ProposedTime.Proposal
    /// The issue's title, its own or looked up, or `nil` for none.
    let title: String?
    let workspace: Workspace
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        // On the key's line, so the numbers sit level in every row, with or without "cut" under them.
        HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
            task
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            // One element, not a Group, whose modifiers would give each
            // column the whole sentence.
            HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: MenuBarLabel.hoursAndMinutes(proposal.agentTime))
                    if proposal.isCut {
                        Text("cut")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .help("No event came for a while, so the agent may have stopped earlier.")
                    }
                }
                .frame(width: ProposalColumns.time, alignment: .trailing)
                Text(verbatim: MenuBarLabel.hoursAndMinutes(proposal.ownTime))
                    .frame(width: ProposalColumns.time, alignment: .trailing)
                Text(verbatim: MenuBarLabel.hoursAndMinutes(proposal.total))
                    .fontWeight(.semibold)
                    .frame(width: ProposalColumns.time, alignment: .trailing)
                Text(verbatim: proposal.blockTime > 0 ? MenuBarLabel.hoursAndMinutes(proposal.blockTime) : "–")
                    .foregroundStyle(Color.muted)
                    .frame(width: ProposalColumns.time, alignment: .trailing)
            }
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(spoken)
            // Accept is the row's action, so Dismiss stays quiet beside it.
            HStack(spacing: 4) {
                Button("Accept", action: accept)
                    .buttonStyle(PanelButtonStyle())
                    .accessibilityLabel(Text("Accept \(proposal.issueKey)"))
                Button(action: dismiss) {
                    Text("Dismiss")
                        .padding(8)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.muted)
                .accessibilityLabel(Text("Dismiss \(proposal.issueKey)"))
            }
            .fixedSize()
            .frame(width: ProposalColumns.actions, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    /// The workspace's dot and the issue's key, then its title.
    private var task: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Circle()
                    .fill(workspace.color.color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(verbatim: proposal.issueKey)
                    .fontWeight(.semibold)
            }
            .lineLimit(1)
            if let title, !title.isEmpty {
                Text(verbatim: title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What VoiceOver reads for the row's numbers, after the task names the issue.
    private var spoken: Text {
        let agent = proposal.isCut
            ? String(localized: "agent \(spokenTime(proposal.agentTime)), cut")
            : String(localized: "agent \(spokenTime(proposal.agentTime))")
        let own = spokenTime(proposal.ownTime)
        let total = spokenTime(proposal.total)
        let block = proposal.blockTime > 0
            ? String(localized: "a block tracked \(spokenTime(proposal.blockTime))")
            : String(localized: "no block")
        return Text("\(agent), you \(own), to log \(total), \(block)")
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
