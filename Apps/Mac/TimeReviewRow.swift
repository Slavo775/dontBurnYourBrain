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
///
/// Narrower than ``ReviewColumns/wideFrom``, it takes two lines: the switch,
/// the issue and the tracked time, then, under the issue, what goes to the
/// tracker and the comment. VoiceOver reads it in that order, as the wide row.
struct ReviewRow: View {
    let row: TimeReview.Row
    /// The issue's title, its own or looked up, or `nil` for none.
    let title: String?
    let workspace: Workspace
    /// Why its issue was not changed, or `nil`.
    let refusal: String?
    /// The meetings' part of its tracked time, or `nil` when it holds none.
    var meetings: TimeInterval?
    var isNarrow = false
    let context: ModelContext
    let chooseIssue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if isNarrow {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: ReviewColumns.spacing) {
                            checkColumn
                            taskAndTracked
                        }
                        // The hours' box and the comment field are both 32 pt, so they line up at the top.
                        HStack(alignment: .top, spacing: ReviewColumns.spacing) {
                            toTrackerColumn
                                .frame(width: ReviewColumns.narrowToTracker, alignment: .leading)
                            commentColumn
                        }
                        .padding(.leading, ReviewColumns.check + ReviewColumns.spacing)
                    }
                } else {
                    HStack(spacing: ReviewColumns.spacing) {
                        checkColumn
                        taskAndTracked
                        toTrackerColumn
                            .frame(width: ReviewColumns.toTracker, alignment: .leading)
                        commentColumn
                    }
                }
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

    private var checkColumn: some View {
        check
            .frame(width: ReviewColumns.check)
    }

    /// The task and the tracked time. A left-out row fades, but what he can still change does not.
    private var taskAndTracked: some View {
        Group {
            task
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            tracked
                .frame(width: ReviewColumns.tracked, alignment: .trailing)
        }
        .opacity(row.isLeftOut ? 0.5 : 1)
    }

    /// What goes to the tracker, or "Choose an issue" for a row without one.
    @ViewBuilder
    private var toTrackerColumn: some View {
        if row.issue != nil {
            toTracker
        } else {
            Button("Choose an issue", action: chooseIssue)
                .buttonStyle(PanelButtonStyle())
        }
    }

    /// The comment, or why a row without an issue stays out.
    private var commentColumn: some View {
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
            if let title, !title.isEmpty {
                Text(verbatim: title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
        }
    }

    /// The tracked time, its meetings' part when it has one, and under them
    /// the agent time he accepted, or its part in breaks.
    private var tracked: some View {
        let note = row.trackedNote
        let time = spokenTime(row.time.tracked)
        return VStack(alignment: .trailing, spacing: 2) {
            Text(verbatim: row.shownTracked)
            if let meetings {
                // Two lines rather than cut, as the column is narrower than the words.
                Text("including \(MenuBarLabel.hoursAndMinutes(meetings)) meetings")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: note.shown)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(meetings.map {
            Text("Tracked \(time), including \(spokenTime($0)) of meetings, \(note.spoken)")
        } ?? Text("Tracked \(time), \(note.spoken)"))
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
    /// The field writes its text back as the focus comes and goes, with no
    /// key pressed. Keeping the notes the row offers keeps nothing, so that
    /// is no change, and every key still reaches the store: a guard here
    /// would compare with a row that has not caught up with fast typing.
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
