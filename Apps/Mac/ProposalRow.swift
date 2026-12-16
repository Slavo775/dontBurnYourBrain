import DontBurnCore
import SwiftUI

/// One proposal: the issue with its workspace's dot and title, or the own
/// task by its reference and title, or the summary, the agent's time, marked
/// when a stretch was cut, his own time, the total, a block's time on the
/// issue, then Accept and Dismiss.
struct ProposalRow: View {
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
                    .accessibilityLabel(Text("Accept \(name)"))
                Button(action: dismiss) {
                    Text("Dismiss")
                        .padding(8)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.muted)
                .accessibilityLabel(Text("Dismiss \(name)"))
            }
            .fixedSize()
            .frame(width: ProposalColumns.actions, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    /// What the row is on: the issue's key, the own task's reference, or
    /// else its title, or the summary.
    private var name: String {
        switch proposal.subject {
        case .issue: proposal.issueKey
        case let .task(task): task.reference ?? task.title
        case let .summary(summary?, _): String(localized: "Summary: \(summary)")
        case .summary(nil, _): String(localized: "No summary")
        }
    }

    /// What shows under ``name``: the issue's title, or the own task's when
    /// its reference names it, or nothing.
    private var subtitle: String? {
        switch proposal.subject {
        case .issue: title
        case let .task(task): task.reference == nil ? nil : task.title
        case .summary: nil
        }
    }

    /// The workspace's dot and ``name``, then ``subtitle``.
    private var task: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Circle()
                    .fill(workspace.color.color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(verbatim: name)
                    .fontWeight(.semibold)
            }
            .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(verbatim: subtitle)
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
