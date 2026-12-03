import AppKit
import DontBurnCore
import SwiftUI

/// The issue picker, as a page: "Issue for" its title with Back, a field that
/// takes typing at once, and the picker's lines, the selected one with the
/// Return key. A click takes a line, as Return does. The issues assigned to
/// the user load when it shows, and the tracker is asked about typed text
/// once typing pauses, each run cancelling the one before.
///
/// It lives in one place, so a block or an entry can show it too, with its
/// keys from ``IssuePicker/handle(_:close:take:)``.
struct IssuePickerView: View {
    @Bindable var picker: IssuePicker
    /// Closes the picker, as Escape does.
    let close: () -> Void
    /// Takes a line, as Return does.
    let take: (IssuePicker.Row) -> Void

    @FocusState private var isFieldFocused: Bool

    var body: some View {
        let selected = picker.selectedRow
        VStack(alignment: .leading, spacing: 12) {
            PanelTitle("Issue for \(picker.title)") {
                PanelBackButton(action: close)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                TextField("Issue", text: $picker.text, prompt: Text(placeholder))
                    .textFieldStyle(.plain)
                    .focused($isFieldFocused)
                    // A plain field with a prompt reads only the prompt, so VoiceOver gets a name by hand.
                    .accessibilityLabel("Issue")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.sunken, in: .rect(cornerRadius: 8))
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(picker.rows, id: \.self) { row in
                            line(row, isSelected: row == selected)
                                .id(row)
                        }
                    }
                    .padding(.bottom, 22)
                }
                .onChange(of: selected) {
                    if let selected {
                        proxy.scrollTo(selected)
                    }
                }
            }
        }
        .onAppear {
            isFieldFocused = true
        }
        .task {
            await picker.loadAssigned()
        }
        .task(id: picker.text) {
            await picker.search()
        }
    }

    /// What the field says while it is empty: that it searches only when the tracker can.
    private var placeholder: LocalizedStringKey {
        picker.canSearch ? "Search, or type a key or an address" : "Type a key or paste an address"
    }

    @ViewBuilder
    private func line(_ row: IssuePicker.Row, isSelected: Bool) -> some View {
        switch row {
        case let .heading(section):
            Text(heading(section))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.muted)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
        case let .loading(section):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(section == .found ? "Searching \(picker.tracker?.name ?? "")…" : "Loading…")
            }
            .foregroundStyle(Color.muted)
        case let .failed(section):
            Text(verbatim: failure(of: section))
                .font(.system(size: 12))
                .foregroundStyle(Color.warn)
                .fixedSize(horizontal: false, vertical: true)
        case .noMatch:
            Text("No match")
                .foregroundStyle(Color.muted)
        case .noIssues:
            Text("No issues in this session yet.")
                .foregroundStyle(Color.muted)
        case .open, .takeOff, .use, .issue:
            Button {
                take(row)
            } label: {
                ChoosableLine(row: row, isSelected: isSelected)
            }
            .buttonStyle(.plain)
        }
    }

    private func heading(_ section: IssuePicker.Section) -> LocalizedStringKey {
        switch section {
        case .current: "Current issue"
        case .earlier: "Earlier in this session"
        case .assigned: "Assigned to me"
        case .found: "Found in \(picker.tracker?.name ?? "")"
        }
    }

    /// What the user reads about the failure of `section`, in its tracker's words.
    private func failure(of section: IssuePicker.Section) -> String {
        guard let error = picker.error(of: section) else { return "" }
        return picker.tracker.map { error.trackerMessage(for: $0.kind) } ?? error.trackerMessage
    }
}

/// A line that does something: open the issue, take it off, use the typed
/// key, or choose an issue by its key and title. The selected one has the
/// sunken background and the Return key.
private struct ChoosableLine: View {
    let row: IssuePicker.Row
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            switch row {
            case let .open(key, _):
                Image(systemName: "arrow.up.forward.square")
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                Text("Open \(key) in the browser")
            case let .takeOff(key):
                Image(systemName: "xmark.circle")
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                Text("Take \(key) off")
            case let .use(issue):
                Image(systemName: "number")
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                Text("Use \(issue.key)")
            case let .issue(issue):
                Text(verbatim: issue.key)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .fixedSize()
                Text(verbatim: issue.title)
            case .heading, .loading, .failed, .noMatch, .noIssues:
                EmptyView()
            }
            Spacer(minLength: 0)
            if isSelected {
                KeyCap("↵")
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .background(isSelected ? Color.sunken : Color.clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

extension IssuePicker {
    /// A key while the picker is open: Escape closes only the picker with
    /// `close`, ↑ and ↓ move its selection, and Return or the keypad's Enter
    /// takes the selected line with `take`, once while it is held. Any other
    /// key without ⌘ or ⌃ types into its field, so no key around it acts.
    /// Returns whether the key was used, or `nil` for a key with ⌘ or ⌃,
    /// which keeps its meaning. While an input method is still composing,
    /// every key is its own.
    func handle(_ event: NSEvent, close: () -> Void, take: (Row) -> Void) -> Bool? {
        if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true {
            return false
        }
        switch event.keyCode {
        case 53:
            close()
        case 126:
            moveSelection(by: -1)
        case 125:
            moveSelection(by: 1)
        case 36, 76:
            if !event.isARepeat, let selectedRow {
                take(selectedRow)
            }
        default:
            return event.modifierFlags.isDisjoint(with: [.command, .control]) ? false : nil
        }
        return true
    }
}

extension SessionColumn {
    /// A key for the sessions' issues, while the column is shown: ⌥⌘1 to
    /// ⌥⌘9, with ⌥⌘ alone, open the picker of the session listed at that
    /// place under the chosen chip, with or without Focus, as ⌘n focuses
    /// it. They are matched by key code, because ⌥ makes a digit another
    /// character. While a picker is open, its keys are
    /// ``IssuePicker/handle(_:close:take:)``'s. Returns whether the key was
    /// used, or `nil` for a key that is not theirs.
    func handleIssueKey(_ event: NSEvent) -> Bool? {
        // The digit keys 1 to 9 of an ANSI keyboard, in order.
        let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if isShown, modifiers == [.command, .option], let place = digitKeyCodes.firstIndex(of: event.keyCode) {
            let rows = list.rows.prefix(SessionList.keyedRowCount)
            if !event.isARepeat, rows.indices.contains(place) {
                openPicker(for: rows[place].id)
            }
            return true
        }
        return picker?.handle(event, close: closePicker, take: take)
    }
}

/// A session row's line for its issue: who set it, its key, and its title,
/// or that the tracker does not know it. VoiceOver reads it as "Issue
/// ACM-412, its title, set by the agent".
struct IssueLine: View {
    let issue: SessionIssue

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: issue.origin == .agent ? "sparkle" : "person.fill")
                .foregroundStyle(Color.muted)
            Text(verbatim: issue.key)
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(issue.isNotFound ? Color.muted : Color.ink)
                .fixedSize()
            if issue.isNotFound {
                Text("not found")
                    .foregroundStyle(Color.warn)
            } else if let title = issue.title {
                Text(verbatim: title)
                    .foregroundStyle(Color.muted)
            }
        }
        .font(.system(size: 12))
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

#Preview("Picker") {
    let tracker = IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success(SampleData.tracker(for: .jira)))
    return IssuePickerView(
        picker: IssuePicker(
            title: "Web shop", current: SampleData.issues[0], earlier: [SampleData.otherIssues[0]],
            tracker: tracker, clock: ContinuousClock(),
        ),
        close: {}, take: { _ in },
    )
    .padding(22)
    .frame(width: 460, height: 460)
    .panelSurface()
}

#Preview("No tracker") {
    IssuePickerView(
        picker: IssuePicker(
            title: "Mobile app", current: Issue(trackerKind: nil, key: "ACM-413", title: "App icon looks blurry"),
            earlier: Array(SampleData.issues.prefix(2)), tracker: nil, clock: ContinuousClock(),
        ),
        close: {}, take: { _ in },
    )
    .padding(22)
    .frame(width: 460, height: 460)
    .panelSurface()
}

#Preview("In the column") {
    let column = SessionColumn.preview(.list)
    column.openPicker(for: "sample-1")
    return SessionColumnView(sessions: column, settings: SettingsNavigation())
        .panelSurface()
        .frame(width: 460, height: 460)
}
