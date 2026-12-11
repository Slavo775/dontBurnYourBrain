import DontBurnCore
import os
import SwiftData
import SwiftUI

/// One row of Time review, as the prototype draws it: the switch, the issue
/// with its workspace's dot and title, the tracked time with its part in
/// breaks or the agent time he accepted, what goes to the tracker with − and
/// + and the row's state in its tracker, and the comment. A row without an
/// issue offers only to choose one, and a row whose worklog's account is gone
/// offers nothing.
struct ReviewRow: View {
    let row: TimeReview.Row
    let workspace: Workspace
    /// Why its issue was not changed, or `nil`.
    let refusal: String?
    let context: ModelContext
    let chooseIssue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: ReviewColumns.spacing) {
                check
                    .frame(width: ReviewColumns.check)
                // A left-out row fades, but what he can still change does not.
                Group {
                    task
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    tracked
                        .frame(width: ReviewColumns.tracked, alignment: .trailing)
                }
                .opacity(row.isLeftOut ? 0.5 : 1)
                Group {
                    if row.issue != nil {
                        toTracker
                    } else {
                        Button("Choose an issue", action: chooseIssue)
                            .buttonStyle(PanelButtonStyle())
                    }
                }
                .frame(width: ReviewColumns.toTracker, alignment: .leading)
                Group {
                    if let issue = row.issue {
                        CommentField(key: issue.key, text: comment)
                    } else {
                        Text("Stays out until you choose an issue.")
                            .foregroundStyle(Color.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .disabled(row.worklogState == .accountGone)
            if let note = refusal ?? stateNote {
                Text(note)
                    .font(.system(size: 12))
                    // A gone account is no error he can fix, so it stays as quiet as its state.
                    .foregroundStyle(refusal == nil && row.worklogState == .accountGone ? Color.muted : Color.bad)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, ReviewColumns.check + ReviewColumns.spacing)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 78)
    }

    /// The switch that leaves the row out, or an empty box for a row without
    /// an issue, which stays out by itself.
    @ViewBuilder
    private var check: some View {
        if let issue = row.issue {
            Toggle(isOn: Binding(get: { !row.isLeftOut }, set: { isIncluded in
                save { try row.keep(isLeftOut: !isIncluded, in: context) }
            })) {
                Text("Include \(issue.key)")
            }
            .toggleStyle(ReviewCheckStyle())
        } else {
            ReviewCheckBox(isOn: false)
                .accessibilityHidden(true)
        }
    }

    /// The workspace's dot and the issue's key, which opens the picker, then its title.
    private var task: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Circle()
                    .fill(workspace.color.color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                if let issue = row.issue {
                    Button(action: chooseIssue) {
                        HStack(spacing: 4) {
                            Text(verbatim: issue.key)
                                .fontWeight(.semibold)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Color.muted)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Change the issue")
                    .accessibilityLabel(Text(verbatim: issue.key))
                } else {
                    Text("No issue")
                        .fontWeight(.semibold)
                }
            }
            .lineLimit(1)
            if let title = row.issue?.title, !title.isEmpty {
                Text(verbatim: title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
        }
    }

    /// The tracked time, and under it the agent time he accepted, or its part in breaks.
    private var tracked: some View {
        let note = row.trackedNote
        return VStack(alignment: .trailing, spacing: 2) {
            Text(verbatim: row.shownTracked)
            Text(verbatim: note.shown)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(Text("Tracked \(spokenTime(row.time.tracked)), \(note.spoken)"))
    }

    /// What goes to the tracker, with − and +, its difference from the
    /// tracked time beside it, and the row's state below.
    private var toTracker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    Button {
                        save { try row.keep(row.stepped(-1), in: context) }
                    } label: {
                        Image(systemName: "minus")
                    }
                    .disabled(row.stepped(-1) == row.toTracker)
                    .accessibilityLabel(Text("\(row.stepMinutes) minutes less"))
                    HoursField(key: row.issue?.key ?? "", time: row.toTracker) { time in
                        save { try row.keep(time, in: context) }
                    }
                    // His own number in the workspace's color, as the prototype marks a changed one.
                    .foregroundStyle(row.ownTime == nil ? Color.ink : workspace.color.color)
                    Button {
                        save { try row.keep(row.stepped(1), in: context) }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(row.stepped(1) == row.toTracker)
                    .accessibilityLabel(Text("\(row.stepMinutes) minutes more"))
                }
                .buttonStyle(StepButtonStyle())
                // A left-out row keeps its number, faded, but it is not changed there.
                .background(Color.sunken.opacity(row.isLeftOut ? 0.4 : 1), in: .rect(cornerRadius: 8))
                .disabled(row.isLeftOut)
                difference
                    .opacity(row.isLeftOut ? 0.5 : 1)
            }
            ReviewState(state: row.worklogState)
            if row.proposed != nil {
                ClearProposedButton(row: row, context: context)
            }
        }
    }

    /// Why the row failed or is not sent, under the row, or `nil` for none.
    private var stateNote: String? {
        switch row.worklogState {
        case let .failed(failure): failure.message
        case .otherAccount:
            String(localized: "Its issue comes from another account than the project's, so it is not sent.")
        case .accountGone:
            String(localized: "The account this worklog went to is gone, so it can't be changed or removed here.")
        default: nil
        }
    }

    /// His number less the tracked time, such as `−0:01`, or nothing when they are the same.
    @ViewBuilder
    private var difference: some View {
        if row.difference != 0 {
            let amount = abs(row.difference)
            let sign = row.difference < 0 ? "−" : "+"
            Text(verbatim: "\(sign)\(MenuBarLabel.hoursAndMinutes(amount))")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .monospacedDigit()
                .accessibilityLabel(row.difference < 0
                    ? Text("\(spokenTime(amount)) less than tracked")
                    : Text("\(spokenTime(amount)) more than tracked"))
        }
    }

    /// His comment, kept as he types and cut to what the tracker takes.
    private var comment: Binding<String> {
        Binding(get: { row.comment }, set: { text in save { try row.keep(comment: text, in: context) } })
    }

    /// Runs `change`, which saves, and logs why it failed.
    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not keep a change to a row: \(error.localizedDescription)")
        }
    }
}

/// The row's state in its tracker under its number, after a dot of its
/// color: amber while something waits, green once it is in the tracker, red
/// when it failed, and muted when nothing goes.
private struct ReviewState: View {
    let state: WorklogState

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(label)
        }
        .font(.system(size: 12))
        .foregroundStyle(color)
    }

    private var label: String {
        switch state {
        case .toSend: String(localized: "to send")
        case .leftOut, .noIssue: String(localized: "left out")
        case .nothingToSend: String(localized: "nothing to send")
        case .otherAccount: String(localized: "not sent")
        case .sent: String(localized: "in the tracker")
        // Short enough for one line in the 170 pt column, as the prototype's "changed, Jira has 3:15".
        case let .changed(seconds):
            String(localized: "changed, tracker has \(MenuBarLabel.hoursAndMinutes(TimeInterval(seconds)))")
        case .toRemove: String(localized: "to remove")
        case .failed: String(localized: "failed")
        case .accountGone: String(localized: "account gone")
        }
    }

    private var color: Color {
        switch state {
        case .toSend, .changed, .toRemove: .warn
        case .sent: .good
        case .failed, .otherAccount: .bad
        case .leftOut, .noIssue, .nothingToSend, .accountGone: .muted
        }
    }
}

extension WorklogFailure {
    /// What the row says about the failure: what went wrong, and what to do.
    var message: String {
        switch self {
        case .unknownIssue: String(localized: "The tracker doesn't know this issue, so it was not sent.")
        case .signInRefused: String(localized: "The tracker refused the sign-in. Check the account in Settings.")
        case .signInMissing:
            String(localized: "The account's sign-in is missing. Remove the account in Settings and add it again.")
        case .keychainRefused:
            String(localized: "The Keychain did not give this account's sign-in. Send again to be asked again.")
        case .noPermission: String(localized: "The account may not log time on this issue.")
        case .unreachable: String(localized: "The tracker could not be reached. Nothing went out. Try again.")
        case .busy: String(localized: "The tracker asked to wait. Try again in a few minutes.")
        case .noAnswer:
            String(localized: "No answer came, so the tracker may have it. Trying again looks for it first.")
        case .unexpectedResponse: String(localized: "The tracker's answer could not be read. Try again later.")
        }
    }
}

/// The comment for the tracker in the prototype's outlined field.
private struct CommentField: View {
    let key: String
    @Binding var text: String

    var body: some View {
        TextField("Comment", text: $text, prompt: Text("Add a comment"))
            .textFieldStyle(.plain)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.surface, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.line))
            .accessibilityLabel(Text("Comment for \(key)"))
    }
}

/// What goes to the tracker, typed as `h:mm` between − and +, kept on
/// Return, when it loses the focus and when it goes away. Anything else goes
/// back to the number before.
private struct HoursField: View {
    let key: String
    let time: TimeInterval
    let keep: (TimeInterval) -> Void

    /// What is typed, or `nil` while it shows `time`.
    @State private var typed: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            "Goes to the tracker",
            text: Binding(get: { typed ?? MenuBarLabel.hoursAndMinutes(time) }, set: { typed = $0 }),
        )
        .labelsHidden()
        .textFieldStyle(.plain)
        .multilineTextAlignment(.center)
        .font(.system(size: 14, weight: .semibold).monospacedDigit())
        .frame(width: 46, height: 32)
        .accessibilityLabel(Text("Hours for \(key)"))
        .focused($isFocused)
        .onSubmit(commit)
        .onChange(of: isFocused) {
            if !isFocused {
                commit()
            }
        }
        // "Back to <day>", ⌘[ and another day take the review away without taking the focus first,
        // so typed hours would be lost. Nothing typed keeps nothing, and keeping never sends.
        .onDisappear(perform: commit)
    }

    private func commit() {
        if let typed, let time = TimeReview.time(typed: typed) {
            keep(time)
        }
        typed = nil
    }
}

/// The prototype's − and + on the number: muted, 28 by 32 pt, darker while pressed.
private struct StepButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(configuration.isPressed ? Color.ink : Color.muted)
            .frame(width: 28, height: 32)
            .background(configuration.isPressed ? Color.line : Color.clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect(cornerRadius: 8))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// The prototype's 20 pt box: ink with a check when on, an outline when off.
private struct ReviewCheckBox: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(isOn ? Color.ink : Color.clear)
            .strokeBorder(isOn ? Color.clear : Color.muted, lineWidth: 1.5)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.surface)
                }
            }
            .frame(width: 20, height: 20)
    }
}

/// A toggle drawn as ``ReviewCheckBox``, which VoiceOver and the keyboard
/// still reach as a checkbox with its label.
private struct ReviewCheckStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ReviewCheckBox(isOn: configuration.isOn)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                configuration.label
            }
            .toggleStyle(.checkbox)
        }
    }
}
