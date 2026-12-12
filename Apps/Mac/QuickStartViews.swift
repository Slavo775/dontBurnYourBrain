import DontBurnCore
import SwiftUI

/// One row per active workspace, with its number key, to start a block for it.
/// A workspace with time off today says so in place of its length, and a
/// start for one that is off asks once first.
///
/// Titled "Switch to", with Back, while a block or a break runs, and "Nothing
/// running", with the planned block above, and "Custom block" and "Take a
/// break" below, while nothing runs. The title and the planned block are the
/// top, see ``PanelSection``, and the rows the middle, which scrolls under the
/// panel's cap. In the expanded panel the workspaces may sit two by two, see ``PanelFit``.
struct WorkspaceList: View {
    let title: LocalizedStringKey
    let countdown: Countdown
    let navigation: PanelNavigation
    let section: PanelSection

    @Environment(\.panelFit) private var fit

    /// How tall a workspace's row is, and the room between two, before they sit two by two.
    static let rowHeight: CGFloat = 56
    static let spacing: CGFloat = 8

    var body: some View {
        let isSwitching = countdown.panel != nil
        switch section {
        case .top:
            PanelTitle(title) {
                if !isSwitching {
                    FreeTimeLine(now: countdown.now, dayOff: countdown.dayOff)
                }
            } trailing: {
                if isSwitching {
                    PanelBackButton { navigation.page = .main }
                } else {
                    ExpandButton(navigation: navigation)
                }
            }
            // The planned block, above the rows and outside their scrolling. Only while nothing runs.
            PanelPlanLine(countdown: countdown, navigation: navigation)
        case .middle:
            VStack(spacing: Self.spacing) {
                let workspaces = countdown.workspaces
                PanelRows(count: workspaces.count, inPairs: fit.pairsWorkspaces, spacing: Self.spacing) { position in
                    row(workspaces[position], at: position)
                }
                .panelRows(\.workspaces, count: workspaces.count, height: Self.rowHeight, spacing: Self.spacing)
                if !isSwitching, !workspaces.isEmpty {
                    Button {
                        navigation.openCustomBlock(workspaces)
                    } label: {
                        StartRow(key: "⌘N", isGhost: true) {
                            Text("Custom block")
                                .fontWeight(.semibold)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if !isSwitching, countdown.hasStore {
                    TakeABreakRow(navigation: navigation)
                }
            }
        case .bottom:
            EmptyView()
        }
    }

    /// The row of `workspace`, the list's `position`th, with its number key.
    private func row(_ workspace: Workspace, at position: Int) -> some View {
        let off = countdown.dayOff.off(workspace.id)
        // Hatched while a start asks first. Time off later today only says so.
        let isOff = off?.asksBeforeStart == true
        return Button {
            navigation.start(workspace, with: countdown)
        } label: {
            StartRow(
                key: WorkspaceRoster.quickStartKey(at: position).map { "\($0)" },
                hatching: isOff ? workspace.color : nil,
            ) {
                WorkspaceDot(color: workspace.color, isOutlined: isOff)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(workspace.name.shownName)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        if !isOff {
                            Text(blockLength(workspace.defaultBlockMinutes))
                                .foregroundStyle(Color.muted)
                                .fixedSize()
                        }
                    }
                    if let off {
                        Text(outOfOfficeText(off))
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .lineLimit(1)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// "Take a break" on the key B, while nothing runs: opens "Break for". It needs no workspace.
struct TakeABreakRow: View {
    let navigation: PanelNavigation

    var body: some View {
        Button {
            navigation.page = .breakLength
        } label: {
            StartRow(key: "B", isGhost: true) {
                Text("Take a break")
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A sunken row: its content on the left and a key on the right. A ghost row
/// is outlined instead of filled, for a quieter, secondary action. The default
/// row, the one Return starts, gets a 2 pt ink outline and the Return key
/// beside its own, so it stands out by shape, not by colour alone. A row of a
/// workspace that is off is hatched in its colour, and its words say so.
struct StartRow<Content: View>: View {
    let key: String?
    var isGhost = false
    var isDefault = false
    var hatching: WorkspaceColor?
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) {
            // Its own stack, so a Spacer inside the content pushes to the row's edge.
            HStack(spacing: 12) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
            if isDefault || key != nil {
                // Return to the left, so the number keys stay in one column.
                HStack(spacing: 6) {
                    if isDefault {
                        KeyCap("↵")
                    }
                    if let key {
                        KeyCap(key)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        // The panel's fit counts on these, see ``WorkspaceList/rowHeight`` and ``QuestionRow/height``.
        .frame(maxWidth: .infinity, minHeight: isGhost ? 44 : 56)
        .background(isGhost || hatching != nil ? Color.clear : Color.sunken, in: .rect(cornerRadius: 12))
        .background {
            if let hatching {
                Hatching(color: hatching.color).clipShape(.rect(cornerRadius: 12))
            }
        }
        .overlay {
            if isDefault {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.ink, lineWidth: 2)
            } else if isGhost {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line)
            }
        }
        .contentShape(.rect(cornerRadius: 12))
    }
}

/// A key shown beside a row, such as a number key, as the prototype's `m-key`.
/// VoiceOver skips it, because the row says what it does.
struct KeyCap: View {
    let key: String

    init(_ key: String) {
        self.key = key
    }

    var body: some View {
        Text(verbatim: key)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.muted)
            // Every ⌘1 to ⌘9 as wide as the others, so the Focus buttons beside them line up.
            .monospacedDigit()
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(Color.keyBackground, in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.line)
            }
            .accessibilityHidden(true)
    }
}

/// The custom block form: a workspace, a project, an issue, a length, a rhythm and a note, then Start.
/// Without a tracked project in the workspace, or without any preset, that row is left out. The
/// issue opens on the one of the project's session that waits or works, and a click on it opens
/// the picker. Return starts, Escape goes back to the list: the panel's keys, as ``CustomBlockKey`` says.
/// The title is the top and Start the bottom, see ``PanelSection``, so Start
/// stays in view while the rows scroll under the panel's cap.
struct CustomBlockForm: View {
    let countdown: Countdown
    @Bindable var navigation: PanelNavigation
    /// The sessions, whose issues and trackers the issue picker offers.
    let sessions: SessionColumn
    let section: PanelSection

    var body: some View {
        switch section {
        case .top:
            PanelTitle("Custom block") {
                PanelBackButton { navigation.page = .main }
            }
        case .middle:
            rows
        case .bottom:
            Button("Start") {
                navigation.startCustomBlock(with: countdown)
            }
            .buttonStyle(PanelWideButtonStyle())
            .disabled(navigation.customWorkspace == nil)
        }
    }

    private var rows: some View {
        VStack(spacing: 8) {
            StartRow(key: nil) {
                Text("Workspace")
                    .foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                Picker("Workspace", selection: $navigation.customWorkspace) {
                    ForEach(countdown.workspaces) { workspace in
                        Text(workspace.name.shownName).tag(Optional(workspace))
                    }
                }
                .labelsHidden()
                .buttonStyle(.borderless)
                // As wide as the name, and cut off rather than wider than the panel.
                .buttonSizing(.fitted)
            }
            let projects = navigation.customWorkspace.map(ProjectRoster.offered(in:)) ?? []
            if !projects.isEmpty {
                StartRow(key: nil) {
                    Text("Project")
                        .foregroundStyle(Color.muted)
                    Spacer(minLength: 0)
                    Picker("Project", selection: projectChoice) {
                        Text("None").tag(Project?.none)
                        ForEach(projects) { project in
                            Text(verbatim: project.name.shownName).tag(Optional(project))
                        }
                    }
                    .labelsHidden()
                    .buttonStyle(.borderless)
                    .buttonSizing(.fitted)
                }
            }
            // Gone for a project untracked in Settings since it was chosen, which Start then drops.
            if Issue.isOffered(for: navigation.customProject) {
                Button {
                    navigation.openCustomIssuePicker(sessions: sessions)
                } label: {
                    StartRow(key: nil) {
                        Text("Issue")
                            .foregroundStyle(Color.muted)
                        Spacer(minLength: 0)
                        IssueKeyAndTitle(issue: navigation.customIssue, none: "None")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Issue")
                .accessibilityValue(navigation.customIssue.map { Text(verbatim: $0.key) } ?? Text("None"))
            }
            StartRow(key: nil) {
                Text("Length")
                    .foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                Picker("Length", selection: $navigation.customMinutes) {
                    ForEach(WorkspaceRoster.blockLengthChoices(including: navigation.customMinutes), id: \.self) {
                        Text(blockLength($0)).tag($0)
                    }
                }
                .labelsHidden()
                .buttonStyle(.borderless)
                .fixedSize()
            }
            if !countdown.presets.isEmpty {
                StartRow(key: nil) {
                    Text("Rhythm")
                        .foregroundStyle(Color.muted)
                    Spacer(minLength: 0)
                    Picker("Rhythm", selection: $navigation.customPreset) {
                        Text("None").tag(FocusPreset.ID?.none)
                        ForEach(countdown.presets) { preset in
                            Text(verbatim: preset.name).tag(Optional(preset.id))
                        }
                    }
                    .labelsHidden()
                    .buttonStyle(.borderless)
                    .buttonSizing(.fitted)
                }
            }
            // Last, so the rows above keep their places.
            StartRow(key: nil) {
                Text("Note")
                    .foregroundStyle(Color.muted)
                NoteField(note: $navigation.customNote)
            }
            MeetingNote(now: countdown.now, minutes: navigation.customMinutes, dayOff: countdown.dayOff)
        }
    }

    /// The project, whose choice also chooses the issue the form opens on.
    private var projectChoice: Binding<Project?> {
        Binding(get: { navigation.customProject }, set: { navigation.chooseCustomProject($0, sessions: sessions) })
    }
}

/// With a store but no workspace: says so, and leads to Settings. A break
/// needs no workspace, so "Take a break" is offered here too. The title is
/// the top, and the rest the middle, see ``PanelSection``.
struct NoWorkspaces: View {
    let navigation: PanelNavigation
    let section: PanelSection

    var body: some View {
        switch section {
        case .top:
            PanelTitle("Nothing running") {
                ExpandButton(navigation: navigation)
            }
        case .middle:
            // The prototype's note, as in its "Day off" panel.
            VStack(alignment: .leading, spacing: 2) {
                Text("No workspaces yet")
                    .fontWeight(.semibold)
                Text("Add a workspace in Settings to start a block.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sunken, in: .rect(cornerRadius: 12))
            TakeABreakRow(navigation: navigation)
            OpenSettingsButton()
                .buttonStyle(PanelWideButtonStyle())
        case .bottom:
            EmptyView()
        }
    }
}

/// The prototype's wide dark button (`m-btn go wide`): ink on the surface,
/// so the panel keeps the workspace colour as its only strong one.
private struct PanelWideButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Color.surface)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color.ink.opacity(configuration.isPressed ? 0.8 : 1), in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
            .opacity(isEnabled ? 1 : 0.45)
    }
}
