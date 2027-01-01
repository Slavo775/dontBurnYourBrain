import DontBurnCore
import SwiftData
import SwiftUI

/// One proposal: the issue with its workspace's dot and title, the own task
/// by its title with its reference, or the summary, the agent's time, marked
/// when a stretch was cut, his own time, the total, a block's time on the
/// issue, then Accept and Dismiss.
///
/// A summary sits among the issues as "Summary:" in muted ink before its
/// words, on up to two lines. Its Accept asks where the time goes before
/// anything is stored, which VoiceOver hears as its hint.
///
/// Narrower than ``ProposalColumns/wideFrom``, the numbers move under the
/// name, in the header's columns, and Accept and Dismiss stay at the end of
/// the name's line.
struct ProposalRow: View {
    let proposal: ProposedTime.Proposal
    /// The issue's title, its own or looked up, or `nil` for none.
    let title: String?
    let workspace: Workspace
    var isNarrow = false
    let accept: () -> Void
    let dismiss: () -> Void

    var body: some View {
        Group {
            if isNarrow {
                // VoiceOver follows the lines: the name, Accept and Dismiss, then the numbers.
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                        task
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        actions
                    }
                    numbers
                }
            } else {
                // On the key's line, so the numbers sit level in every row, with or without "cut" under them.
                HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                    task
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    numbers
                    actions
                }
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    /// The agent's time, marked when cut, his own, the total and a block's time.
    private var numbers: some View {
        let time = ProposalColumns.time(isNarrow: isNarrow)
        // One element, not a Group, whose modifiers would give each
        // column the whole sentence.
        return HStack(alignment: .firstTextBaseline, spacing: ProposalColumns.spacing(isNarrow: isNarrow)) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: MenuBarLabel.hoursAndMinutes(proposal.agentTime))
                if proposal.isCut {
                    Text("cut")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        .help("No event came for a while, so the agent may have stopped earlier.")
                }
            }
            .frame(width: time, alignment: .trailing)
            Text(verbatim: MenuBarLabel.hoursAndMinutes(proposal.ownTime))
                .frame(width: time, alignment: .trailing)
            Text(verbatim: MenuBarLabel.hoursAndMinutes(proposal.total))
                .fontWeight(.semibold)
                .frame(width: time, alignment: .trailing)
            Text(verbatim: proposal.blockTime > 0 ? MenuBarLabel.hoursAndMinutes(proposal.blockTime) : "–")
                .foregroundStyle(Color.muted)
                .frame(width: time, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(spoken)
    }

    /// Accept, the row's action, and Dismiss, which stays quiet beside it.
    private var actions: some View {
        HStack(spacing: 4) {
            // "Accept" with no ellipsis, as a meeting's, which opens its form, so every Accept lines up.
            Button("Accept", action: accept)
                .buttonStyle(PanelButtonStyle())
                .accessibilityLabel(Text("Accept \(proposal.shownName)"))
                .accessibilityHint(proposal.choices.isEmpty ? Text(verbatim: "") : Text("Asks where the time goes"))
            Button(action: dismiss) {
                Text("Dismiss")
                    .padding(8)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.muted)
            .accessibilityLabel(Text("Dismiss \(proposal.shownName)"))
        }
        .fixedSize()
        .frame(width: ProposalColumns.actions, alignment: .trailing)
    }

    /// What shows under the name: the issue's title, or that the time goes
    /// onto an own task, with its reference, or nothing.
    private var subtitle: Text? {
        switch proposal.subject {
        case .issue:
            title.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) }
        case let .task(task):
            task.reference.map { Text("Own task · \($0)") } ?? Text("Own task")
        case .summary:
            nil
        }
    }

    /// The workspace's dot and the name, then ``subtitle``. VoiceOver reads
    /// them as one: "ACM-412, Checkout redirect", "Import retries, Own task
    /// GLX-101", "Summary: Fix the checkout redirect loop" or "No summary".
    private var task: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(workspace.color.color)
                    .frame(width: 8, height: 8)
                    // On the baseline, so it stays beside the first line of a summary on two.
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                    .accessibilityHidden(true)
                name
            }
            if let subtitle {
                subtitle
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The issue's key, the own task's title, or the summary after a muted
    /// "Summary:", whole in its tooltip, or "No summary".
    @ViewBuilder
    private var name: some View {
        switch proposal.subject {
        case .issue:
            Text(verbatim: proposal.issueKey)
                .fontWeight(.semibold)
                .lineLimit(1)
        case let .task(task):
            Text(verbatim: task.title)
                .fontWeight(.semibold)
                .lineLimit(1)
        case let .summary(summary?, _):
            Text("Summary: \(Text(verbatim: summary).fontWeight(.semibold).foregroundStyle(Color.ink))")
                .foregroundStyle(Color.muted)
                .lineLimit(2)
                .help(Text(verbatim: summary))
        case .summary(nil, _):
            Text("No summary")
                .fontWeight(.semibold)
                .lineLimit(1)
        }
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

extension ProposedTime.Proposal {
    /// What the proposal is on, in a sentence's words: the issue's key, the
    /// own task's title, "Summary: …" or "No summary".
    var shownName: String {
        switch subject {
        case .issue: issueKey
        case let .task(task): task.title
        case let .summary(summary?, _): String(localized: "Summary: \(summary)")
        case .summary(nil, _): String(localized: "No summary")
        }
    }
}

#if DEBUG
@MainActor
extension ProposedTime.Proposal {
    /// Web shop's sample time under the summary "Fix the checkout redirect
    /// loop", read from the sample data in `context`, for previews, or `nil`
    /// when it could not be read.
    static func sample(in context: ModelContext) -> Self? {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        // A preview without the proposal shows nothing, so failing is fine here.
        let proposed = try? ProposedTime(
            log: SessionScenario.list.agentTime(projects: projects, now: now), ownMinutes: 10, in: context,
            now: now, calendar: .current, keepsTime: { _ in true },
        )
        return proposed?.proposals.first { proposal in
            guard case .summary(_?, _) = proposal.subject else { return false }
            return proposal.project.name == "Web shop"
        }
    }
}

#Preview {
    if let container = ModelContainer.sample, let proposal = ProposedTime.Proposal.sample(in: container.mainContext) {
        if let workspace = proposal.project.workspace {
            // Wide, then as narrow as the smallest window draws it.
            VStack(spacing: 0) {
                ForEach([false, true], id: \.self) { isNarrow in
                    ProposalRow(
                        proposal: proposal, title: nil, workspace: workspace, isNarrow: isNarrow,
                        accept: {}, dismiss: {},
                    )
                    .frame(width: isNarrow ? 335 : 844)
                }
            }
            .padding(.horizontal, 28)
        }
    }
}
#endif
