import DontBurnCore
import SwiftData
import SwiftUI

/// "Add as meeting" on a meeting that was not tracked: one click in its
/// calendar's workspace, or a menu of workspaces for a calendar with none.
///
/// A small neutral button, as the prototype's `m-btn` on a tinted strip
/// (`m-ooo`): the surface color, a 1 pt outline, ink text. The menu says so
/// with a chevron. In a narrow lane it says only "Add", so the title stays.
struct AddMeeting: View {
    let workspace: Workspace?
    let workspaces: [Workspace]
    let add: (UUID) -> Void
    var isCompact = false

    /// The same, saying only "Add".
    var compact: Self {
        var compact = self
        compact.isCompact = true
        return compact
    }

    var body: some View {
        Group {
            if let workspace {
                Button { add(workspace.id) } label: { label(isMenu: false) }
            } else {
                Menu {
                    ForEach(workspaces) { workspace in
                        Button(workspace.name.shownName) { add(workspace.id) }
                    }
                } label: {
                    label(isMenu: true)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        // The whole words on the short one, and no tag where the button says them.
        .help(isCompact ? Text("Add as meeting") : Text(verbatim: ""))
    }

    private func label(isMenu: Bool) -> some View {
        HStack(spacing: 4) {
            Text(isCompact ? "Add" : "Add as meeting")
            if isMenu {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.muted)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 7)
        .frame(height: 16)
        .background(Color.surface, in: .rect(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).strokeBorder(Color.line)
        }
        .contentShape(.rect(cornerRadius: 5))
    }

    /// The same, as VoiceOver's actions on the item, which reads as one.
    @ViewBuilder var actions: some View {
        if let workspace {
            Button("Add as meeting") { add(workspace.id) }
        } else {
            // SwiftUI hands these actions to the accessibility API last first,
            // so the reversed list reads in the workspaces' order from Settings.
            ForEach(workspaces.reversed()) { workspace in
                Button("Add as meeting in \(workspace.name.shownName)") { add(workspace.id) }
            }
        }
    }
}

#Preview {
    let container = ModelContainer.sample
    // A preview that cannot read the sample shows no button, so failing is fine here.
    let workspaces = (try? container?.mainContext.fetch(FetchDescriptor<Workspace>(
        sortBy: [SortDescriptor(\.sortOrder)],
    ))) ?? []
    VStack(alignment: .trailing, spacing: 12) {
        if let acme = workspaces.first {
            AddMeeting(workspace: acme, workspaces: workspaces) { _ in }
            AddMeeting(workspace: acme, workspaces: workspaces) { _ in }.compact
        }
        AddMeeting(workspace: nil, workspaces: workspaces) { _ in }
        AddMeeting(workspace: nil, workspaces: workspaces) { _ in }.compact
    }
    .padding(20)
    .background(Color.muted.opacity(0.14))
}
