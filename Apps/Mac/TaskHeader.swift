import AppKit
import DontBurnCore
import SwiftUI

/// A task's detail's head: its project as Time review heads it, its title,
/// "Done" for a done task, its reference, its note and its actions, and
/// why it takes no time when its project's is not tracked.
struct TaskHeader: View {
    let task: OwnTask
    let actions: TaskActions
    /// Whether it takes intervals, or `nil` while that could not be read.
    let takesIntervals: Bool?
    /// Starts a block on the task, or `nil` when none may start, which hides Start block.
    var start: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let project = task.project {
                Text("\(project.workspace?.name.shownName ?? "") · \(project.name.shownName)")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                    .padding(.bottom, 4)
            }
            Text(verbatim: task.title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(task.state == .done ? Color.muted : Color.ink)
                .accessibilityAddTraits(.isHeader)
            if task.state == .done {
                Label("Done", systemImage: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.muted)
                    .padding(.top, 4)
            }
            if let reference = task.reference {
                referenceLine(reference)
                    .padding(.top, 6)
            }
            if !task.note.isEmpty {
                Text(verbatim: task.note)
                    .textSelection(.enabled)
                    .padding(.top, 10)
            }
            buttons
                .padding(.top, 14)
            if takesIntervals == false {
                Text("This project's time is not tracked, so its tasks take no time.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    /// Start block, the dark one, when a block may start, Proposed's pair,
    /// Edit… and Done or Reopen, as small buttons, and Delete…, which
    /// removes, as muted words.
    private var buttons: some View {
        HStack(spacing: 4) {
            if let start {
                Button("Start block", action: start)
                    .buttonStyle(PanelButtonStyle(isProminent: true))
            }
            Button("Edit…") { actions.edit(task) }
                .buttonStyle(PanelButtonStyle())
            actions.markButton(for: task)
                .buttonStyle(PanelButtonStyle())
            Button {
                actions.delete(task)
            } label: {
                Text("Delete…")
                    .padding(8)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.muted)
        }
    }

    /// The reference, in the tint with an arrow when it is an `https`
    /// address that opens in the browser, muted otherwise.
    @ViewBuilder
    private func referenceLine(_ reference: String) -> some View {
        if let address = task.issue.browserAddress {
            // Only an `https` address, and only because the owner asked.
            Button {
                NSWorkspace.shared.open(address)
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: reference)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .help(Text("Open in the browser"))
            .accessibilityLabel(Text(verbatim: reference))
            .accessibilityHint(Text("Open in the browser"))
        } else {
            Text(verbatim: reference)
                .foregroundStyle(Color.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}
