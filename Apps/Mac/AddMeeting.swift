import DontBurnCore
import SwiftData
import SwiftUI

/// A meeting's button: "Add as meeting" on a meeting that was not tracked,
/// "Count for Acme" on one that has not started, each one click in its
/// workspace or a menu of workspaces when it has none, or "Remove from
/// tracked time" on one that was added or counted, which asks first.
///
/// A small neutral button, as the prototype's `m-btn` on a tinted strip
/// (`m-ooo`): the surface color, a 1 pt outline, ink text. The menu says so
/// with a chevron. In a narrow lane it says only "Add", "Count" or
/// "Remove", so the title stays, and in a timeline lane narrower still it
/// shows only its icon, the menu's without its chevron.
struct AddMeeting: View {
    let workspace: Workspace?
    let workspaces: [Workspace]
    let add: (UUID) -> Void
    var isCompact = false
    /// What the button does: add or count in a workspace, or remove.
    var step = MeetingStep.add
    /// "Remove from tracked time", which the button asks for on
    /// ``MeetingStep/remove``, and the item's actions and menu offer beside
    /// add, or `nil` when there is nothing to take back.
    var remove: (() -> Void)?
    /// What a click on the button does, for VoiceOver's press on its item:
    /// the step, through the workspace dialog when there is no single
    /// workspace, or the question before Remove. `nil` without an offer.
    var press: (() -> Void)?

    /// "Remove from tracked time", asked for with `remove`.
    static func removing(_ remove: @escaping () -> Void) -> Self {
        Self(workspace: nil, workspaces: [], add: { _ in }, step: .remove, remove: remove)
    }

    /// The same, saying only "Add", "Count" or "Remove".
    var compact: Self {
        var compact = self
        compact.isCompact = true
        return compact
    }

    /// Whether it shows only its icon, for a timeline lane too narrow for "Add".
    var isIcon = false

    /// The same as a small icon, + for Add and Count and − for Remove, with
    /// the whole words in its tooltip. A menu drops its chevron, so a short
    /// meeting keeps part of its title, and a click still opens it.
    var icon: Self {
        var icon = compact
        icon.isIcon = true
        return icon
    }

    var body: some View {
        Group {
            if step == .remove {
                Button { remove?() } label: { label(isMenu: false) }
            } else if let workspace {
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
        .help(isCompact ? fullTitle : Text(verbatim: ""))
    }

    /// What the button says in full.
    private var fullTitle: Text {
        switch step {
        case .add: Text("Add as meeting")
        case .count: workspace.map { Text("Count for \($0.name.shownName)") } ?? Text("Count for…")
        case .remove: Text("Remove from tracked time")
        }
    }

    /// What a short button says.
    private var shortTitle: Text {
        switch step {
        case .add: Text("Add")
        case .count: Text("Count")
        case .remove: Text("Remove")
        }
    }

    /// The icon of a button that shows only its icon: Add and Count each put
    /// the meeting into tracked time, and Remove takes it out.
    private var symbol: String {
        step == .remove ? "minus" : "plus"
    }

    private func label(isMenu: Bool) -> some View {
        HStack(spacing: 4) {
            if isIcon {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .accessibilityLabel(fullTitle)
            } else {
                isCompact ? shortTitle : fullTitle
            }
            if isMenu, !isIcon {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.muted)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color.ink)
        .lineLimit(1)
        .padding(.horizontal, isIcon ? 4 : 7)
        .frame(height: 16)
        .background(Color.surface, in: .rect(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).strokeBorder(Color.line)
        }
        .contentShape(.rect(cornerRadius: 5))
    }

    /// The same, as VoiceOver's actions on the item, which reads as one:
    /// the step, then "Remove from tracked time" when it is offered beside it.
    @ViewBuilder var actions: some View {
        // SwiftUI hands these actions to the accessibility API last first,
        // so they are written in reverse, and read in the order of Settings.
        if let remove, step != .remove {
            Button("Remove from tracked time", action: remove)
        }
        switch step {
        case .add:
            if let workspace {
                Button("Add as meeting") { add(workspace.id) }
            } else {
                ForEach(workspaces.reversed()) { workspace in
                    Button("Add as meeting in \(workspace.name.shownName)") { add(workspace.id) }
                }
            }
        case .count:
            ForEach((workspace.map { [$0] } ?? workspaces).reversed()) { workspace in
                Button("Count for \(workspace.name.shownName)") { add(workspace.id) }
            }
        case .remove:
            Button("Remove from tracked time") { remove?() }
        }
    }

    /// The same, as the item's context menu: each step in the order of
    /// Settings, then "Remove from tracked time" when it is offered beside it.
    @ViewBuilder var menuItems: some View {
        switch step {
        case .add:
            if let workspace {
                Button("Add as meeting") { add(workspace.id) }
            } else {
                ForEach(workspaces) { workspace in
                    Button("Add as meeting in \(workspace.name.shownName)") { add(workspace.id) }
                }
            }
        case .count:
            ForEach(workspace.map { [$0] } ?? workspaces) { workspace in
                Button("Count for \(workspace.name.shownName)") { add(workspace.id) }
            }
        case .remove:
            Button("Remove from tracked time…") { remove?() }
        }
        if let remove, step != .remove {
            Button("Remove from tracked time…", action: remove)
        }
    }

    /// A meeting's menu: the steps of `adding`, then, apart from them,
    /// "Log to KEY…" of `logs`, then the marks of `attendance`, "Not going"
    /// and "Not going to any".
    @ViewBuilder
    static func menuItems(
        _ adding: AddMeeting?, _ attendance: MeetingAttendance?, _ logs: MeetingLogs? = nil,
    ) -> some View {
        adding?.menuItems
        if adding != nil, logs != nil {
            Divider()
        }
        logs?.menuItems
        if adding != nil || logs != nil, attendance != nil {
            Divider()
        }
        attendance?.menuItems
    }

    /// A meeting's menu, its steps and marks as `items`, behind a muted
    /// "more" button, for the panel's "Today", where a labelled button such
    /// as "Count for Acme" would leave a title about 100 pt of the 320 pt column.
    static func more(@ViewBuilder _ items: () -> some View) -> some View {
        Menu(content: items) {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 14))
                .foregroundStyle(Color.muted)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text("Meeting actions"))
    }
}

extension AddMeeting {
    /// The button `offer` shows, its steps taken by `actions`, or `nil` when
    /// it offers nothing.
    init?(_ offer: MeetingOffer, actions: MeetingActions) {
        let meeting = offer.meeting
        let remove = offer.canRemove ? { actions.remove(meeting) } : nil
        switch offer.step {
        case .add:
            self.init(workspace: offer.workspace, workspaces: offer.choices, add: { actions.add(meeting, $0) })
            self.remove = remove
        case .count:
            self.init(workspace: offer.workspace, workspaces: offer.choices, add: { actions.count(meeting, $0) })
            step = .count
        case .remove:
            self = .removing { actions.remove(meeting) }
        case nil:
            return nil
        }
        press = offer.step.map { step in { actions.take(step, offer) } }
    }
}

/// VoiceOver's press on an item whose button takes a step, which does what
/// a click on the button does. Any other item gets no press at all.
struct MeetingPress: ViewModifier {
    let press: (() -> Void)?

    func body(content: Content) -> some View {
        if let press {
            content.accessibilityAction(.default, press)
        } else {
            content
        }
    }
}

extension View {
    /// The context menu of a meeting's `adding`, its `logs` and its marks,
    /// or no menu at all, so an entry's own menu, "Log to KEY…", is the only
    /// one it has.
    @ViewBuilder
    func meetingMenu(
        _ adding: AddMeeting?, _ attendance: MeetingAttendance?, _ logs: MeetingLogs? = nil,
    ) -> some View {
        if adding != nil || attendance != nil || logs != nil {
            contextMenu { AddMeeting.menuItems(adding, attendance, logs) }
        } else {
            self
        }
    }
}

#if DEBUG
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
            AddMeeting(workspace: acme, workspaces: workspaces) { _ in }.icon
            AddMeeting(workspace: acme, workspaces: workspaces, add: { _ in }, step: .count)
            AddMeeting(workspace: acme, workspaces: workspaces, add: { _ in }, step: .count).icon
        }
        AddMeeting(workspace: nil, workspaces: workspaces) { _ in }
        AddMeeting(workspace: nil, workspaces: workspaces) { _ in }.compact
        AddMeeting(workspace: nil, workspaces: workspaces) { _ in }.icon
        AddMeeting(workspace: nil, workspaces: workspaces, add: { _ in }, step: .count)
        AddMeeting.removing {}
        AddMeeting.removing {}.compact
        AddMeeting.removing {}.icon
    }
    .padding(20)
    .background(Color.muted.opacity(0.14))
}
#endif
