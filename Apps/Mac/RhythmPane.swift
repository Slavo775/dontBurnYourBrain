import DontBurnCore
import SwiftData
import SwiftUI

/// The Rhythm tab: the focus presets on the left, the chosen one's form on the right.
struct RhythmPane: View {
    @Environment(\.modelContext) private var context
    @Query(sort: PresetRoster.order) private var presets: [FocusPreset]
    @Query(sort: \Workspace.sortOrder) private var workspaces: [Workspace]

    @State private var selection: FocusPreset.ID?
    /// The preset the dialog asks about, by its name, because the dialog
    /// outlives the preset it removes.
    @State private var removalCandidate: PresetName?
    /// The preset whose name field takes the focus next, set on create.
    @State private var nameFocusRequest: FocusPreset.ID?
    @State private var changes = SettingsChanges("presets")

    private var roster: PresetRoster {
        PresetRoster(context: context)
    }

    private var selected: FocusPreset? {
        presets.first { $0.id == selection }
    }

    var body: some View {
        Group {
            if presets.isEmpty {
                ContentUnavailableView {
                    Label("No presets yet", systemImage: "clock")
                } description: {
                    Text("A preset splits a block into focus intervals and breaks.")
                } actions: {
                    Button("Create a preset", action: create)
                        .buttonStyle(.borderedProminent)
                }
            } else {
                SettingsList {
                    List(presets, selection: $selection) { preset in
                        Text(verbatim: PresetName(preset).name)
                    }
                } bar: {
                    ListBarButton(.add, "Add a preset", action: create)
                    ListBarButton(.remove, "Remove this preset") { removalCandidate = selected.map(PresetName.init) }
                        .disabled(selected.map { !names(using: $0).isEmpty } ?? true)
                } detail: {
                    detail
                }
            }
        }
        .saysWhatFailed(changes)
        .onAppear {
            if selection == nil {
                selection = presets.first?.id
            }
        }
        .confirmationDialog(
            "Remove “\(removalCandidate?.name ?? "")”?",
            isPresented: $removalCandidate.isPresent,
            presenting: removalCandidate,
        ) { candidate in
            Button("Remove", role: .destructive) { remove(candidate.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Blocks that already follow it keep their rhythm.")
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let selected {
            PresetForm(
                preset: selected,
                usedBy: names(using: selected),
                nameFocusRequest: $nameFocusRequest,
                save: save,
            )
            .id(selected.id)
        } else {
            Text("Choose a preset")
                .foregroundStyle(.secondary)
        }
    }

    /// The names of the workspaces that keep `preset` from being removed.
    private func names(using preset: FocusPreset) -> [String] {
        PresetRoster.workspaces(naming: preset, among: workspaces).map { workspace in
            let name = workspace.name.shownName
            return workspace.isArchived ? String(localized: "\(name) (archived)") : name
        }
    }

    private func create() {
        changes.perform("create a preset") {
            let preset = try roster.create(baseName: String(localized: "New preset"))
            selection = preset.id
            nameFocusRequest = preset.id
        }
    }

    private func remove(_ id: FocusPreset.ID) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        changes.perform("remove a preset") {
            let rest = presets.filter { $0.id != id }
            try roster.remove(presets[index])
            selection = rest.isEmpty ? nil : rest[min(index, rest.count - 1)].id
        }
    }

    private func save() {
        changes.perform("save a preset") {
            try context.save()
        }
    }
}

/// The chosen preset's settings.
private struct PresetForm: View {
    let preset: FocusPreset
    /// The workspaces that keep it from being removed.
    let usedBy: [String]
    @Binding var nameFocusRequest: FocusPreset.ID?
    let save: () -> Void

    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // The same form as a workspace's.
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    label("Name")
                    TextField("Name", text: value(\.name))
                        .labelsHidden()
                        .accessibilityLabel("Name")
                        .focused($isNameFocused)
                }
                GridRow {
                    label(LocalizedStringResource(
                        "Focus",
                        comment: "Label: a rhythm's focus interval, the minutes of work before a break. A noun.",
                    ))
                    HStack {
                        NumberField("Focus minutes", value: value(\.focusMinutes), in: PresetRoster.minuteRange)
                        unit("min")
                    }
                }
                GridRow {
                    label("Break")
                    HStack {
                        NumberField("Break minutes", value: value(\.breakMinutes), in: PresetRoster.minuteRange)
                        unit("min")
                    }
                }
                GridRow {
                    label("Long break")
                    // The owner's drawing: a checkbox beside its minutes and the
                    // rounds below, both gone while there is no long break.
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
                        GridRow {
                            Toggle("Long break", isOn: value(\.hasLongBreak))
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                            if preset.hasLongBreak {
                                HStack {
                                    NumberField(
                                        "Long break minutes",
                                        value: value(\.longBreakMinutes),
                                        in: PresetRoster.minuteRange,
                                    )
                                    unit("min")
                                }
                            }
                        }
                        if preset.hasLongBreak {
                            GridRow {
                                unit("after")
                                HStack {
                                    NumberField(
                                        "Rounds before the long break",
                                        value: value(\.roundsBeforeLongBreak),
                                        in: PresetRoster.roundRange,
                                    )
                                    unit("rounds")
                                }
                            }
                        }
                    }
                }
                GridRow {
                    label("After a break")
                    Picker("After a break", selection: value(\.resumesAfterBreak)) {
                        Text("Resume by itself").tag(true)
                        Text("Wait for me").tag(false)
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                }
            }
            .controlSize(.large)
            Spacer(minLength: 0)
            // At the bottom, beside the − it explains.
            if !usedBy.isEmpty {
                Text("Used by \(usedBy.formatted(.list(type: .and))), so it can't be removed.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    // However many workspaces, the form stays where it is.
                    .lineLimit(3)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .onChange(of: nameFocusRequest, initial: true) {
            guard nameFocusRequest == preset.id else { return }
            nameFocusRequest = nil
            // A turn later, as for a new workspace: the form is being swapped in.
            Task { isNameFocused = true }
        }
    }

    /// A value of the preset, saved as soon as it is set. A number field sets
    /// its value when it loses the focus, which can be as its form goes away.
    private func value<Value>(_ path: ReferenceWritableKeyPath<FocusPreset, Value> & Sendable) -> Binding<Value> {
        Binding {
            preset[keyPath: path]
        } set: {
            preset[keyPath: path] = $0
            save()
        }
    }

    private func label(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .frame(width: 130, alignment: .trailing)
    }

    /// A word beside a number. VoiceOver skips it, because the number's label says it.
    private func unit(_ word: LocalizedStringKey) -> some View {
        Text(word)
            .accessibilityHidden(true)
    }
}

/// A workspace's default rhythm, with its minutes below it, in the workspace's form.
struct WorkspaceRhythmPicker: View {
    @Bindable var workspace: Workspace

    @Query(sort: PresetRoster.order) private var presets: [FocusPreset]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Rhythm", selection: $workspace.focusPreset) {
                Text("None").tag(FocusPreset?.none)
                ForEach(presets) { preset in
                    Text(verbatim: PresetName(preset).name).tag(Optional(preset))
                }
            }
            .labelsHidden()
            // As wide as its name, and cut off rather than wider than the form.
            .buttonSizing(.fitted)
            if let preset = workspace.focusPreset {
                Text("\(preset.focusMinutes) min focus, \(preset.breakMinutes) min break")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A number typed or stepped, brought into its range when it is edited.
private struct NumberField: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>

    init(_ title: LocalizedStringKey, value: Binding<Int>, in range: ClosedRange<Int>) {
        self.title = title
        _value = value
        self.range = range
    }

    var body: some View {
        HStack(spacing: 4) {
            // A hidden label gives a field no name for VoiceOver, unlike the stepper.
            TextField(title, value: edited, format: .number)
                .accessibilityLabel(title)
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
            Stepper(title) {
                value = PresetRoster.number(value, steppedBy: 1, in: range)
            } onDecrement: {
                value = PresetRoster.number(value, steppedBy: -1, in: range)
            }
            .accessibilityValue(Text(value, format: .number))
        }
        .labelsHidden()
    }

    private var edited: Binding<Int> {
        Binding {
            value
        } set: {
            value = PresetRoster.number($0, replacing: value, in: range)
        }
    }
}

#Preview("Sample data") {
    if let container = ModelContainer.sample {
        RhythmPane()
            .modelContainer(container)
            .frame(width: 760, height: 470)
    }
}

#Preview("No presets") {
    // A preview without a store simply shows nothing.
    if let container = try? ModelStore.inMemory() {
        RhythmPane()
            .modelContainer(container)
            .frame(width: 760, height: 470)
    }
}
