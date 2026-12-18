import AppKit
import DontBurnCore
import SwiftUI

/// The issue picker, as a page: "Issue for" its title with Back, a field that
/// takes typing at once, and the picker's lines, the selected one with the
/// Return key. A click takes a line, as Return does. The issues assigned to
/// the user load when it shows, and the tracker is asked about typed text
/// once typing pauses, each run cancelling the one before.
///
/// It lives in one place, so a block or an entry shows it too, with its
/// keys from ``IssuePicker/handle(_:close:take:)``.
struct IssuePickerView: View {
    @Bindable var picker: IssuePicker
    /// Closes the picker, as Escape does.
    let close: () -> Void
    /// Takes a line, as Return does.
    let take: (IssuePicker.Row) -> Void
    /// Whether the issue is a session's, whose earlier issues are its own,
    /// or a block's or an entry's, whose are the project's recent ones.
    var isForSession = true
    /// What shows between the title and the field for a meetings issue, or `nil`.
    var intro: IssuePickerIntro?
    /// The project whose own tasks the lines read by, see
    /// ``DontBurnCore/Issue/words(in:)``, or `nil`, so an own task reads by
    /// its saved title. Its identifier is never shown.
    var project: Project?
    /// Whether it lists a project's own tasks, so it speaks of tasks: "Task
    /// for" in its title, its field, and "Open tasks" over what it lists.
    var isForTasks = false

    @FocusState private var isFieldFocused: Bool

    var body: some View {
        // The New task page, in the list's place until it adds a task or goes back.
        // The page reads the picker, never an unwrapped binding, which would trap once `newTask` is gone.
        if picker.newTask != nil {
            NewTaskPage(picker: picker) { picker.addNewTask(take: take) }
        } else {
            list
        }
    }

    @ViewBuilder private var list: some View {
        let selected = picker.selectedRow
        // Once per update: each line compares itself with the first.
        let rows = picker.rows
        VStack(alignment: .leading, spacing: 14) {
            PanelTitle(isForTasks ? "Task for \(picker.title)" : "Issue for \(picker.title)") {
                PanelBackButton(action: close)
            }
            // One line, so a long name is cut and never pushes Back.
            .lineLimit(1)
            intro
            // Nothing to type for a picker that offers no issue, only the current one's actions.
            if picker.offersIssues {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.muted)
                        .accessibilityHidden(true)
                    TextField(fieldName, text: $picker.text, prompt: Text(placeholder))
                        .textFieldStyle(.plain)
                        .focused($isFieldFocused)
                        // A plain field with a prompt reads only the prompt, so VoiceOver gets a name by hand.
                        .accessibilityLabel(fieldName)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color.sunken, in: .rect(cornerRadius: 8))
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows, id: \.self) { row in
                            line(row, isSelected: row == selected, isFirst: row == rows.first)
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
            // A turn later, once the field is in the window. Asked for in this
            // update, before the field's AppKit view exists, the focus is
            // dropped once an accessibility client such as VoiceOver has read
            // the app, and typed keys would go nowhere.
            Task { isFieldFocused = true }
        }
        // Again for another picker, as when a meetings issue's project changes.
        .task(id: ObjectIdentifier(picker)) {
            await picker.loadAssigned()
        }
        .task(id: picker.text) {
            await picker.search()
        }
    }

    /// The field's name, which VoiceOver reads.
    private var fieldName: LocalizedStringKey {
        isForTasks ? "Task" : "Issue"
    }

    /// What the field says while it is empty: that it searches only when the
    /// tracker can. Own tasks are searched, never named by a typed key.
    private var placeholder: LocalizedStringKey {
        if isForTasks {
            "Search by title or reference"
        } else {
            picker.canSearch ? "Search, or type a key or an address" : "Type a key or paste an address"
        }
    }

    @ViewBuilder
    private func line(_ row: IssuePicker.Row, isSelected: Bool, isFirst: Bool) -> some View {
        switch row {
        case let .heading(section):
            // Indented as the lines' text, with the column's group spacing.
            Text(heading(section))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.muted)
                .padding(.top, isFirst ? 0 : 14)
                .padding(.bottom, 4)
                .padding(.leading, 10)
                .accessibilityAddTraits(.isHeader)
        case let .loading(section):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(section == .found ? "Searching \(picker.tracker?.name ?? "")…" : "Loading…")
            }
            .modifier(StatusLine())
        case let .failed(section):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .accessibilityHidden(true)
                Text(verbatim: failure(of: section))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12))
            .foregroundStyle(Color.bad)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        case .noMatch:
            Text("No match")
                .modifier(StatusLine())
        case .noIssues:
            Text(isForTasks ? "No open tasks." : isForSession ? "No issues in this session yet." : "No issues yet.")
                .modifier(StatusLine())
        case .open, .takeOff, .use, .issue, .newTask:
            Button {
                if let row = picker.choose(row) {
                    take(row)
                }
            } label: {
                ChoosableLine(
                    row: row, isSelected: isSelected, current: picker.current?.words(in: project), project: project,
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func heading(_ section: IssuePicker.Section) -> LocalizedStringKey {
        switch section {
        case .current: "Current issue"
        case .earlier: isForSession ? "Earlier in this session" : "Recent"
        case .assigned: isForTasks ? "Open tasks" : "Assigned to me"
        case .found: "Found in \(picker.tracker?.name ?? "")"
        case .tasks: "Tasks"
        }
    }

    /// What the user reads about the failure of `section`, in its tracker's words.
    private func failure(of section: IssuePicker.Section) -> String {
        guard let error = picker.error(of: section) else { return "" }
        return picker.tracker.map { error.trackerMessage(for: $0.kind) } ?? error.trackerMessage
    }
}

/// A line that only says something: loading, or that nothing is there. As
/// tall as a line that does something, and indented as its text.
private struct StatusLine: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 12))
            .foregroundStyle(Color.muted)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
    }
}

/// A line that does something: open the issue, take it off, use the typed
/// key, or choose an issue by its key and title, an own task by its
/// reference, if any, and title, as ``DontBurnCore/Issue/words(in:)`` reads
/// them. The selected one has the sunken background and the Return key.
private struct ChoosableLine: View {
    let row: IssuePicker.Row
    let isSelected: Bool
    /// How the current issue reads, which the lines that open it or take it off name.
    let current: IssueWords?
    /// The project whose own tasks the issues' lines read by.
    let project: Project?

    var body: some View {
        HStack(spacing: 8) {
            switch row {
            case .newTask:
                icon("plus")
                Text("New task…")
            case let .open(key, _):
                icon("arrow.up.forward.square")
                Text("Open \(current?.name ?? key) in the browser")
            case let .takeOff(key):
                icon("xmark.circle")
                Text("Take \(current?.name ?? key) off")
            case let .use(issue):
                icon("number")
                Text("Use \(issue.key)")
            case let .issue(issue):
                let words = issue.words(in: project)
                if let key = words.key {
                    // A tracker's key is never cut. A task's reference, such as an address, keeps its end.
                    Text(verbatim: key)
                        .fontWeight(.medium)
                        .monospacedDigit()
                        .truncationMode(.middle)
                        .fixedSize(horizontal: key == issue.key, vertical: false)
                }
                Text(verbatim: words.title)
                    .truncationMode(.tail)
                    .padding(.leading, 2)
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

    /// An action's icon, in a slot of one width, so the actions' text lines up.
    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .foregroundStyle(Color.muted)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}

extension IssuePicker {
    /// A key while the picker is open: Escape closes only the picker with
    /// `close`, ↑ and ↓ move its selection, and Return or the keypad's Enter
    /// takes the selected line with `take`, once while it is held, as
    /// ``DontBurnCore/IssuePicker/choose(_:)`` hands it on. On the New task
    /// page, Escape goes back to the list and Return adds the task, see
    /// ``addNewTask(take:)``. Any other key without ⌘ or ⌃ types into a
    /// field, so no key around it acts. Returns whether the key was used, or
    /// `nil` for a key with ⌘ or ⌃, which keeps its meaning. While an input
    /// method is still composing, every key is its own.
    func handle(_ event: NSEvent, close: () -> Void, take: (Row) -> Void) -> Bool? {
        if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true {
            return false
        }
        if newTask != nil {
            return handleNewTaskKey(event, take: take)
        }
        switch event.keyCode {
        case 53:
            close()
        case 126:
            moveSelection(by: -1)
        case 125:
            moveSelection(by: 1)
        case 36, 76:
            if !event.isARepeat, let row = selectedRow.flatMap(choose) {
                take(row)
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
