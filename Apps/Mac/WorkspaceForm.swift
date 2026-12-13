import DontBurnCore
import SwiftData
import SwiftUI

/// The chosen workspace's settings. Read-only while it is archived.
struct WorkspaceForm: View {
    @Bindable var workspace: Workspace
    let quickStartKey: Int?
    @Binding var nameFocusRequest: Workspace.ID?
    let save: () -> Void
    let restore: () -> Void

    @FocusState private var isNameFocused: Bool
    /// The trackers, or `nil` when they cannot be used, which leaves Round to out.
    @Environment(TrackerConnections.self) private var connections: TrackerConnections?
    /// The day's hours of Settings, General, where the workspace's own start
    /// when they are switched on, or `nil` outside Settings, as in a preview.
    @Environment(WorkingHoursSetting.self) private var dayHours: WorkingHoursSetting?

    /// Whether Time review can show the workspace's rows, as its sidebar item
    /// decides, so its rounding step matters.
    private var showsRounding: Bool {
        guard let connections else { return false }
        return TimeReview.isOffered(for: workspace) { connections.keepsTime($0) }
    }

    var body: some View {
        // Scrolls rather than grows, as the project form: the window keeps its
        // size, and every row shows, with own working hours and a rhythm too.
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if workspace.isArchived {
                    HStack {
                        Label("Archived", systemImage: "archivebox")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore", action: restore)
                    }
                }
                // The prototype's form: a 130 pt column of muted, right-aligned
                // labels and 16 pt between rows, with Round to, Breaks and
                // Working hours between Rhythm and Quick start. Round to shows
                // only for a workspace whose rows Time review can show, and
                // Starts at and Ends at only while it has hours of its own.
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                    GridRow {
                        label("Name")
                        TextField("Name", text: $workspace.name)
                            .labelsHidden()
                            .accessibilityLabel("Name")
                            .focused($isNameFocused)
                    }
                    GridRow {
                        label("Color")
                        ColorSwatches(selection: $workspace.color)
                    }
                    GridRow {
                        label("Default block")
                        Picker("Default block", selection: $workspace.defaultBlockMinutes) {
                            ForEach(
                                WorkspaceRoster.blockLengthChoices(including: workspace.defaultBlockMinutes),
                                id: \.self,
                            ) {
                                Text(blockLength($0)).tag($0)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    GridRow {
                        label("Rhythm")
                        WorkspaceRhythmPicker(workspace: workspace)
                    }
                    if showsRounding {
                        GridRow {
                            label("Round to")
                            Picker("Round to", selection: $workspace.roundingStepMinutes) {
                                ForEach(
                                    WorkspaceRoster.roundingStepChoices(including: workspace.roundingStepMinutes),
                                    id: \.self,
                                ) {
                                    Text("\($0) min").tag($0)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    GridRow {
                        label("Breaks")
                        labeledSwitch("Breaks count as working time", isOn: $workspace.breaksCount)
                    }
                    GridRow {
                        label("Working hours")
                        labeledSwitch("Own working hours", isOn: Binding(
                            get: { workspace.workingHours != nil },
                            // On, they start from the day's hours. Off, the workspace works the day's.
                            set: { workspace.workingHours = $0 ? dayHours?.hours ?? .standard : nil },
                        ))
                    }
                    if let own = workspace.workingHours {
                        GridRow {
                            label("Starts at")
                            WorkingHoursStepper(.start, of: own, spoken: "Own working day starts at") {
                                workspace.workingHours = $0
                            }
                        }
                        GridRow {
                            label("Ends at")
                            WorkingHoursStepper(.end, of: own, spoken: "Own working day ends at") {
                                workspace.workingHours = $0
                            }
                        }
                    }
                    if !workspace.isArchived {
                        GridRow {
                            label("Quick start")
                            Group {
                                if let quickStartKey {
                                    Text("Shown on key \(quickStartKey)")
                                } else {
                                    Text("No number key")
                                }
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .controlSize(.large)
                .disabled(workspace.isArchived)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: workspace.name) { save() }
        .onChange(of: workspace.colorKey) { save() }
        .onChange(of: workspace.defaultBlockMinutes) { save() }
        .onChange(of: workspace.focusPreset?.id) { save() }
        .onChange(of: workspace.roundingStepMinutes) { save() }
        .onChange(of: workspace.breaksCount) { save() }
        .onChange(of: workspace.workingHours) { save() }
        .onChange(of: nameFocusRequest, initial: true) {
            guard nameFocusRequest == workspace.id else { return }
            nameFocusRequest = nil
            // Not in this update: the form is being swapped in and the list's
            // selection is changing, and focus set now ends on the sidebar
            // outline. A turn later the field is in the window, takes focus
            // and selects its text, so typing replaces the name.
            Task { isNameFocused = true }
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .frame(width: 130, alignment: .trailing)
    }

    /// A small switch with its words beside it, as the project form's Track time switch.
    private func labeledSwitch(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            // VoiceOver reads the switch's own label. Dimmed with the switch,
            // as a disabled control's label is.
            Text(title)
                .foregroundStyle(workspace.isArchived ? .secondary : .primary)
                .accessibilityHidden(true)
        }
    }
}

/// The six palette colors as round buttons, the chosen one ringed.
private struct ColorSwatches: View {
    @Binding var selection: WorkspaceColor

    var body: some View {
        // 22 pt swatches 12 pt apart. The chosen one gets a 2 pt ring in its
        // own color, 2 pt out, as in the prototype.
        HStack(spacing: 8) {
            ForEach(WorkspaceColor.allCases, id: \.self) { color in
                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 22, height: 22)
                        .padding(2)
                        .overlay {
                            if color == selection {
                                Circle().strokeBorder(color.color, lineWidth: 2)
                                    .padding(-2)
                            }
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.name)
                .accessibilityAddTraits(color == selection ? .isSelected : [])
            }
        }
        // Line the row label up with the middle of the swatches.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
    }
}

#Preview("Acme") {
    let container = ModelContainer.sample
    let acme = try? container?.mainContext.fetch(FetchDescriptor<Workspace>(
        predicate: #Predicate { $0.name == "Acme" },
    )).first
    if let container, let acme {
        WorkspaceForm(workspace: acme, quickStartKey: 1, nameFocusRequest: .constant(nil), save: {}, restore: {})
            .modelContainer(container)
            .environment(TrackerConnections.sample)
            .frame(width: 539, height: 420)
    }
}
