import DontBurnCore
import SwiftData
import SwiftUI

/// The sessions on this Mac in three groups, with their filter chips, or why
/// there are none. While a session's issue picker is open, the picker takes
/// the column's place.
struct SessionColumnView: View {
    let sessions: SessionColumn
    let settings: SettingsNavigation

    static let width: CGFloat = 460
    private static let inset: CGFloat = 22

    var body: some View {
        if let picker = sessions.picker {
            IssuePickerView(picker: picker, close: sessions.closePicker, take: sessions.take)
                // A view of its own for each picker, so one opened with ⌥⌘n over
                // another also focuses its field and loads its assigned issues.
                .id(ObjectIdentifier(picker))
                .padding([.horizontal, .top], Self.inset)
                .frame(width: Self.width, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 0) {
                Text("Sessions")
                    .font(.system(size: 15, weight: .semibold))
                    .fixedSize()
                Spacer(minLength: 10)
                if !sessions.list.isEmpty {
                    // Closer together when there are many, and scrolled
                    // sideways when they still do not fit.
                    ViewThatFits(in: .horizontal) {
                        SessionChips(sessions: sessions)
                        SessionChips(sessions: sessions, inset: 6)
                        ScrollView(.horizontal) {
                            SessionChips(sessions: sessions)
                        }
                        .scrollIndicators(.never)
                        // The track ends round, also where it is cut off.
                        .clipShape(.rect(cornerRadius: 8))
                    }
                }
            }
            .frame(minHeight: 36)

            if sessions.list.isEmpty {
                NoSessionsNote(reason: sessions.noSessions, settings: settings)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sessions.list.sections) { section in
                            SessionGroupView(
                                section: section, isFirst: section == sessions.list.sections.first, sessions: sessions,
                            )
                        }
                    }
                    .frame(width: Self.width - 2 * Self.inset, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Self.inset)
                }
                // To the panel's edge, so a scroll bar lies in the padding and
                // the rows keep their width.
                .padding(.trailing, -Self.inset)
            }
        }
        .padding([.horizontal, .top], Self.inset)
        .frame(width: Self.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The filter chips: All, one per workspace with a session, and Other.
private struct SessionChips: View {
    let sessions: SessionColumn
    /// The space on either side of a chip's text.
    var inset: CGFloat = 9

    var body: some View {
        HStack(spacing: 0) {
            ForEach(sessions.list.chips) { chip in
                let isChosen = chip.filter == sessions.list.filter
                Button {
                    sessions.show(chip.filter)
                } label: {
                    label(chip)
                        .fontWeight(isChosen ? .semibold : .regular)
                        .foregroundStyle(isChosen ? Color.ink : Color.muted)
                        .monospacedDigit()
                        .lineLimit(1)
                        .padding(.horizontal, inset)
                        .padding(.vertical, 5)
                        .background(isChosen ? Color.surface : Color.clear, in: .rect(cornerRadius: 6))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(isChosen ? Color.line : Color.clear)
                        }
                        .contentShape(.rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .font(.system(size: 12))
        .padding(2)
        .background(Color.sunken, in: .rect(cornerRadius: 8))
    }

    private func label(_ chip: SessionList.Chip) -> Text {
        switch chip.filter {
        case .all: Text("All \(chip.count)")
        case .workspace: Text(verbatim: "\((chip.workspaceName ?? "").shownName) \(chip.count)")
        case .other: Text("Other \(chip.count)")
        }
    }
}

/// One group's heading and rows.
private struct SessionGroupView: View {
    let section: SessionList.Section
    let isFirst: Bool
    let sessions: SessionColumn

    @Environment(OtherTools.self) private var tools: OtherTools?

    var body: some View {
        Text(section.group.title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(section.group == .needsYou ? Color.warn : Color.muted)
            .padding(.top, isFirst ? 0 : 14)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
        ForEach(section.rows) { row in
            SessionRow(
                row: row, key: sessions.list.key(of: row.id), note: sessions.notes[row.id],
                isFocusRunning: sessions.focusing != nil, focus: { sessions.focus(row.id) },
                chooseIssue: { sessions.openPicker(for: row.id) },
                openIssue: { sessions.openIssueAddress(of: row.id) },
                takeIssueOff: { sessions.takeIssueOff(of: row.id) }, tools: tools,
            )
            .overlay(alignment: .top) {
                if row != section.rows.first {
                    Color.line.frame(height: 1)
                }
            }
        }
    }
}

extension SessionGroup {
    /// The group's name, as its heading in the column says it.
    var title: LocalizedStringKey {
        switch self {
        case .needsYou: "Needs you"
        case .working: "Working"
        case .idle: "Idle"
        }
    }
}

/// One session: its tile with the state's dot, its project or folder, then
/// its profile and terminal, or what the last Focus came to, then its issue,
/// its Focus button in Terminal, iTerm2, VS Code and Cursor, for an idle one
/// the time since its last event, and the ⌘1 to ⌘9 that focuses it. A click
/// on the name or the lines under it opens the issue picker.
///
/// A right-click opens the session in the owner's other tools, see
/// ``OpenSessionButtons``, and does nothing while there is none.
///
/// VoiceOver reads the row as one element, its issue too. Focus, choosing an
/// issue, opening the issue in the browser, taking it off and the right-click
/// menu's items are its actions.
private struct SessionRow: View {
    let row: SessionList.Row
    /// The n of the row's ⌘n, or `nil` past the ninth row.
    let key: Int?
    /// What the last Focus came to, when the row says it.
    let note: FocusOutcome?
    /// Whether a Focus runs, this row's or another's. One runs at a time.
    let isFocusRunning: Bool
    let focus: () -> Void
    /// Opens the row's issue picker.
    let chooseIssue: () -> Void
    /// Opens the row's issue in the browser.
    let openIssue: () -> Void
    /// Takes the row's issue off.
    let takeIssueOff: () -> Void
    /// The owner's other tools, or `nil` for none.
    let tools: OtherTools?

    var body: some View {
        HStack(spacing: 12) {
            SessionTile(color: row.color, group: row.group)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.name)
                    .fontWeight(.semibold)
                if let noteText {
                    // Two lines, so a note beside Focus and the idle time is never cut.
                    Text(noteText)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.warn)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(verbatim: row.source)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
                if let issue = row.issue {
                    IssueLine(issue: issue)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture(perform: chooseIssue)
            if row.canFocus {
                Button(.focusSession, action: focus)
                    .buttonStyle(PanelButtonStyle(isProminent: true))
                    .fixedSize()
                    .disabled(isFocusRunning)
                    // The row's action, below, so the row stays one element.
                    .accessibilityHidden(true)
            }
            if let idleTime = row.idleTime {
                Text(text(idleTime))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .fixedSize()
            }
            if let key {
                KeyCap("⌘\(key)")
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 52)
        .modifier(OpenSessionMenu(row: row, tools: tools))
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            // Offered only while the button works, since the column ignores a
            // second Focus while one runs, and VoiceOver would say nothing.
            if row.canFocus, !isFocusRunning {
                Button(.focusSession, action: focus)
            }
            Button("Choose an issue", action: chooseIssue)
            if let issue = row.issue {
                if let address = row.openAddress {
                    Button(action: openIssue) { OpenIssueText(name: issue.key, address: address) }
                }
                Button("Take \(issue.key) off", action: takeIssueOff)
            }
            if let tools {
                OpenSessionButtons(row: row, tools: tools)
            }
        }
    }

    /// What the last Focus came to, for the line under the name, or `nil` to
    /// show the profile and terminal.
    private var noteText: LocalizedStringKey? {
        let terminal = row.terminal?.name ?? ""
        switch note {
        case .gone: return "This session's tab is gone."
        case .timedOut: return "\(terminal) didn't answer. A dialog may be open."
        case .failed: return "\(terminal) could not be brought forward."
        case .notRunning: return "\(terminal) is not running."
        case .focused, .denied, .notSent, nil: return nil
        }
    }

    private func text(_ idleTime: SessionList.IdleTime) -> LocalizedStringKey {
        switch idleTime {
        case .lessThanAMinute: "less than 1 min"
        case let .minutes(count): "\(count) min"
        case let .hours(count): "\(count) h"
        case let .days(count): "\(count) d"
        }
    }
}

/// Why the column is empty. Without the hook, a link to where it is installed.
private struct NoSessionsNote: View {
    let reason: NoSessions
    let settings: SettingsNavigation

    var body: some View {
        switch reason {
        case .noneRunning:
            Text("No sessions on this Mac.")
                .foregroundStyle(Color.muted)
        case .hookNotInstalled:
            VStack(alignment: .leading, spacing: 12) {
                Text("The hook is not installed, so no session shows here.")
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                OpenSettingsButton(title: "Open Settings, Sessions", link: (.sessions, settings))
                    .buttonStyle(PanelButtonStyle())
            }
        }
    }
}

#if DEBUG
extension SessionColumn {
    /// The sample sessions of `scenario`, at the sample's time, for previews.
    static func preview(_ scenario: SessionScenario) -> SessionColumn {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        let container = ModelContainer.sample
        let localContainer = ModelContainer.sampleFolders(for: container)
        var monitor: SessionMonitor?
        if let container, let localContainer, let root = Bundle.main.sampleRoot {
            // A preview without its sessions still shows the column, so failing is fine here.
            try? SampleData.seedFolders(
                scenario.folders, into: localContainer.mainContext, projects: container.mainContext, root: root,
            )
            monitor = (try? scenario.store(root: root, now: now)).map { SessionMonitor(sample: $0) }
        }
        let column = SessionColumn(
            monitor: monitor, focus: TerminalFocus(isSample: true), container: container,
            localContainer: localContainer, fixedTime: now,
            tracker: TrackerConnections.sample.pickerTracker(for:scope:in:),
        ) { scenario.hooks }
        column.isShown = true
        return column
    }
}
#endif

/// A session row's line for its issue: who set it, its key, and its title,
/// or that the tracker does not know it. VoiceOver reads it as "Issue
/// ACM-412, its title, set by the agent".
struct IssueLine: View {
    let issue: SessionIssue

    var body: some View {
        HStack(spacing: 4) {
            // Small and in one slot, so the keys of the agent's and the owner's issues line up.
            Image(systemName: issue.origin == .agent ? "sparkle" : "person.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.muted)
                .frame(width: 12)
            // Never cut: the title gives way first.
            Text(verbatim: issue.key)
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(issue.isNotFound ? Color.muted : Color.ink)
                .fixedSize()
            Group {
                if issue.isNotFound {
                    Text("not found")
                        .foregroundStyle(Color.warn)
                } else if let title = issue.title {
                    Text(verbatim: title)
                        .foregroundStyle(Color.muted)
                        .truncationMode(.tail)
                }
            }
            .padding(.leading, 2)
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .accessibilityRepresentation {
            HStack {
                Text("Issue \(issue.key)")
                if issue.isNotFound {
                    Text("not found")
                } else if let title = issue.title {
                    Text(verbatim: title)
                }
                Text(issue.origin == .agent ? "set by the agent" : "set by you")
            }
        }
    }
}

#if DEBUG
#Preview("Sessions") {
    SessionColumnView(sessions: .preview(.list), settings: SettingsNavigation())
        .panelSurface()
        .frame(width: 460, height: 460)
}

#Preview("No sessions") {
    SessionColumnView(sessions: .preview(.empty), settings: SettingsNavigation())
        .panelSurface()
        .frame(width: 460, height: 460)
}

#Preview("No hook") {
    SessionColumnView(sessions: .preview(.noHook), settings: SettingsNavigation())
        .panelSurface()
        .frame(width: 460, height: 460)
}
#endif
