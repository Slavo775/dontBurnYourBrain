import DontBurnCore
import SwiftData
import SwiftUI

/// The command bar: one field, the results for what was typed, and two lines
/// that say what else can be typed and which keys act at once.
struct CommandBarView: View {
    @Bindable var model: CommandBarModel
    /// Takes the result at the index, as Return does.
    let take: (Int) -> Void

    var body: some View {
        let results = model.results
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                TextField("Command", text: $model.text, prompt: Text("Type a workspace or a command"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    // A plain field with a prompt reads only the prompt, so VoiceOver gets a name by hand.
                    .accessibilityLabel("Command")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            // With the field empty, only a planned block that is due shows.
            if !model.text.isEmpty || !results.isEmpty {
                BarLine()
                if results.isEmpty {
                    Text("No match")
                        .foregroundStyle(Color.muted)
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                }
                let commandReturn = model.commandReturnSelection
                ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                    Button { take(index) } label: {
                        ResultRow(
                            result: result,
                            now: model.countdown.now,
                            plan: model.countdown.plan,
                            isSelected: index == model.selection,
                            takesCommandReturn: index == commandReturn && index != model.selection,
                            hasFailed: index == model.failedSelection,
                            isConfirming: index == model.confirming,
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            BarLine()
            BarHints(example: example, hasQuickStarts: !model.quickStarts.isEmpty)
        }
        .font(.system(size: 13))
        .foregroundStyle(Color.ink)
        .frame(width: 580)
        .background(Color.surface, in: .rect(cornerRadius: 16))
        .clipShape(.rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Color.ring)
        }
    }

    /// A start to show as an example, such as `acme 1h`, from the first workspace's first word.
    private var example: String? {
        model.quickStarts.first?.name.split(whereSeparator: \.isWhitespace).first.map { "\($0.lowercased()) 1h" }
    }
}

/// One result: what it does, and the issue's key or why it cannot when it
/// cannot. The selected one has the sunken background and the Return key,
/// and the one ⌘ Return takes instead has ⌘↵. A start for a workspace that
/// is off says how in place of the key, and once asked, that Return again
/// starts it anyway.
private struct ResultRow: View {
    let result: BarResult
    /// The moment a planned block is said due or next at.
    let now: Date
    /// Today's plan, which says how long a planned block's start runs, or `nil` without a store.
    let plan: DuePlan?
    let isSelected: Bool
    let takesCommandReturn: Bool
    let hasFailed: Bool
    let isConfirming: Bool

    var body: some View {
        HStack(spacing: 12) {
            icon
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(reason == nil ? Color.ink : Color.muted)
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        // A task's title can be long, and the row stays 54 pt. A reason stays whole.
                        .lineLimit(reason == nil ? 1 : nil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if reason == nil, isSelected || takesCommandReturn {
                KeyCap(isSelected ? "↵" : "⌘↵")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(isSelected ? Color.sunken : Color.clear)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var icon: some View {
        if case .takeDayOff = result.action {
            dayOffIcon
        } else if case .takeBackDayOff = result.action {
            dayOffIcon
        } else if let workspace {
            // Outlined while the start asks first, as the hatched row in the panel.
            WorkspaceDot(color: workspace.color, isOutlined: result.timeOff?.asksBeforeStart == true)
        } else {
            Image(systemName: symbol)
                .foregroundStyle(Color.muted)
        }
    }

    /// The away icon of a day off, in its workspace's colour, or muted for every workspace.
    private var dayOffIcon: some View {
        Image(systemName: awaySymbol)
            .foregroundStyle(workspace?.color.color ?? Color.muted)
    }

    /// The workspace a start or a day off names, or `nil` for any other row.
    private var workspace: Workspace? {
        switch result.action {
        case let .start(workspace, _, _), let .startWithoutIssue(workspace, _): workspace
        case let .takeDayOff(workspace), let .takeBackDayOff(workspace): workspace
        case let .startPlanned(block): block.workspace
        default: nil
        }
    }

    /// The small line: why the row cannot be taken, otherwise the key of the
    /// issue it starts on, an own task by its reference, else its title, an
    /// open issue by its number and title, and when a planned block is, or
    /// `nil` for none.
    private var detail: String? {
        if let reason {
            return reason
        }
        if let off = result.timeOff {
            let text = outOfOfficeText(off)
            return isConfirming ? String(localized: "\(text). Press Return again to start anyway.") : text
        }
        if case let .startPlanned(block) = result.action {
            return plannedWhen(block, at: now)
        }
        switch result.action {
        case let .start(_, _, .key(key, _)?): return key
        case let .start(_, _, .task(task)?): return task.issue.words(in: task.project).name
        case let .start(_, _, .open(issue, _)?): return "\(issue.key) \(issue.title)"
        default: return nil
        }
    }

    private var symbol: String {
        switch result.action {
        case .start, .startWithoutIssue, .startPlanned: "circle"
        case .pause: "pause"
        case .resume: "play"
        case .startBreak, .plannedBreak, .endBreak: "cup.and.heat.waves"
        case .extend: "plus"
        case .endBlock: "stop"
        case .takeDayOff, .takeBackDayOff: awaySymbol
        }
    }

    private var title: String {
        switch result.action {
        case let .start(workspace, minutes, _):
            String(localized: "Start \(workspace.name.shownName) for \(blockLength(minutes))")
        case let .startWithoutIssue(workspace, minutes):
            String(localized: "Start \(workspace.name.shownName) for \(blockLength(minutes)) without an issue")
        case .pause: String(localized: "Pause")
        case .resume: String(localized: "Resume")
        case let .startBreak(minutes): String(localized: "Break for \(blockLength(minutes))")
        case let .plannedBreak(minutes): String(localized: "Break now, \(blockLength(minutes))")
        case .endBreak: String(localized: "End break")
        case .extend: String(localized: "Add 15 minutes")
        case .endBlock: String(localized: "End block")
        case .takeDayOff, .takeBackDayOff: dayOffTitle(result.action) ?? ""
        case let .startPlanned(block):
            if let shortened = plan.flatMap({ shortenedLength($0.length(of: block)) }) {
                String(localized: "Start the planned \(workspaceName) block \(shortened)")
            } else {
                String(localized: "Start the planned \(workspaceName) block for \(blockLength(block.plannedMinutes))")
            }
        }
    }

    private var reason: String? {
        if hasFailed {
            return String(localized: "This can't be done right now.")
        }
        return switch result.refusal {
        case nil: nil
        case .nothingRunning: String(localized: "Nothing is running.")
        case .paused: String(localized: "The block is paused. Resume first.")
        case .notPaused: String(localized: "Nothing is paused.")
        case .onBreak: String(localized: "A break is already running.")
        case .noBlock: String(localized: "No block is running.")
        case .tooLong: String(localized: "A break can't be longer than a day.")
        case .blockTooLong: String(localized: "A block can't be longer than a day.")
        case let .noProject(prefix): String(localized: "No tracked project of \(workspaceName) uses \(prefix).")
        case let .severalProjects(prefix):
            String(localized: "More than one project of \(workspaceName) uses \(prefix).")
        case .noJiraProject: String(localized: "No tracked project of \(workspaceName) uses Jira.")
        case .severalJiraProjects:
            String(localized: "More than one project of \(workspaceName) uses Jira. Type the whole key.")
        case let .noScope(project):
            String(localized: "Choose a Jira project for \(project.shownName) under Tracker in Settings.")
        case let .noProjectForIssue(key): String(localized: "No tracked project of \(workspaceName) has \(key).")
        case let .severalProjectsForIssue(key):
            String(localized: """
            More than one project of \(workspaceName) has \(key). Start it from the panel, where you choose the project.
            """)
        case .offInCalendar:
            String(localized: "The day off comes from an Out of office entry. Change it in the calendar.")
        case .offForEveryWorkspace:
            String(localized: "Every workspace has today off. Type off alone to take it back.")
        }
    }

    /// The name of the workspace a start names, as shown.
    private var workspaceName: String {
        workspace?.name.shownName ?? ""
    }
}

/// What else can be typed, and the keys that act at once with the field empty.
private struct BarHints: View {
    /// A start to show, such as `acme 1h`, or `nil` without workspaces.
    let example: String?
    let hasQuickStarts: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("You can also type")
                ForEach([example, "break 10", "+15", "pause", "end"].compactMap(\.self), id: \.self) {
                    Chip(text: $0)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            if hasQuickStarts {
                BarLine()
                HStack(spacing: 8) {
                    Text("Or press one key while the field is empty")
                    KeyCap("1–3")
                    Text("start a workspace")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Something to type, as the prototype's `m-code`.
private struct Chip: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(Color.keyBackground, in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.line)
            }
    }
}

/// The 1 pt line between the bar's parts.
private struct BarLine: View {
    var body: some View {
        Color.line.frame(height: 1)
    }
}

#if DEBUG
@MainActor
private func previewModel(_ text: String) -> CommandBarModel {
    let countdown = Countdown(container: .sample, fixedTime: Date(timeIntervalSince1970: 1_768_466_490))
    let model = CommandBarModel(countdown: countdown)
    model.text = text
    return model
}

#Preview("Empty") {
    CommandBarView(model: previewModel("")) { _ in }
}

#Preview("A result") {
    CommandBarView(model: previewModel("ac 2h")) { _ in }
}

#Preview("Refused") {
    CommandBarView(model: previewModel("end")) { _ in }
}

#Preview("An issue") {
    CommandBarView(model: previewModel("ac 2h 412")) { _ in }
}

#Preview("A refused key") {
    CommandBarView(model: previewModel("ac 2h ACMAPP-3")) { _ in }
}

#Preview("A task") {
    CommandBarView(model: previewModel("glo import")) { _ in }
}

#Preview("No match") {
    CommandBarView(model: previewModel("xyz")) { _ in }
}
#endif
