import AppKit
import DontBurnCore
import SwiftUI

// What the owner says of the issue of the running block, or of the one that
// ended last: that it is done, or a note, see ``DontBurnCore/IssueStep``.
// Its form is a page of the panel. The lines on the main page offer it once
// a block ended, and tell what was said.

extension PanelNavigation {
    /// Shows the main page as the panel opens. A form left open waits with
    /// its text, and a line that was read is gone.
    func opened() {
        page = .main
        issueSteps.panelOpened()
    }

    /// Opens the form of `kind` for the issue of `block`, in place of the page shown.
    func openIssueStep(_ kind: IssueStep.Kind, for block: TimeBlock, sessions: SessionColumn) {
        issueSteps.open(kind, for: block) { sessions.stepTracker(for: $0) }
        guard issueSteps.open != nil else { return }
        pageBeforeStep = page
        page = .issueStep
    }

    /// Opens the form of `step`, which its tracker did not take, in place of the main page.
    func openMissedStep(_ step: IssueStep) {
        issueSteps.open(missed: step)
        pageBeforeStep = .main
        page = .issueStep
    }

    /// Closes the form with nothing said, and the page before it shows again.
    func closeIssueStep() {
        issueSteps.close()
        page = pageBeforeStep
    }

    /// Tells the tracker what the form says. Once the tracker has it, the
    /// main page shows, with the line that tells it.
    func confirmIssueStep() {
        guard let step = issueSteps.open else { return }
        // Not the page's task: once confirmed, it goes out, also when the panel closes.
        Task {
            await issueSteps.confirm()
            guard step.isOver else {
                // The form tells why while it shows. Once he left it, the main page does.
                if issueSteps.open !== step, step.error != nil {
                    AccessibilityNotification.Announcement(step.notSaid).post()
                }
                return
            }
            AccessibilityNotification.Announcement(step.said).post()
            // Unless he left the form in the meantime.
            if page == .issueStep, issueSteps.open == nil {
                closeIssuePicker()
                page = .main
            }
        }
    }

    /// A key while the form shows, as ``DontBurnCore/IssueStep/press(_:isComposing:)``
    /// says, or `nil` when it does not show or the key keeps its meaning.
    func handleStepKey(_ event: NSEvent) -> Bool? {
        guard page == .issueStep, let step = issueSteps.open else { return nil }
        let isComposing = (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true
        switch step.press(PressedKey(event), isComposing: isComposing) {
        case .used: break
        case .goBack: closeIssueStep()
        case .confirm: confirmIssueStep()
        case .passOn: return false
        case .keepsMeaning: return nil
        }
        return true
    }
}

extension IssueStep {
    /// What was said, for the line that tells it.
    var said: String {
        switch kind {
        case .finish where isFinished: String(localized: "\(issue.key) is done")
        case .finish: String(localized: "\(issue.key) is in progress again")
        case .note where isProblem: String(localized: "Problem noted on \(issue.key)")
        case .note: String(localized: "Note added to \(issue.key)")
        }
    }

    /// That it was not said, for the line that tells why.
    var notSaid: String {
        switch kind {
        case .finish: String(localized: "\(issue.key) was not finished")
        case .note: String(localized: "Note not added to \(issue.key)")
        }
    }

    /// What the user reads when the tracker did not take it for `error`.
    /// Asked again nothing is there twice, so an answer that was lost needs no look.
    func message(_ error: any Error) -> String {
        if case IssueTrackerError.noAnswer = error {
            return String(localized: "No answer came. Try again, and it is there once.")
        }
        if case IssueStepError.earlierIsThere = error {
            return String(localized: "Your earlier text is there after all. Press again to add this one too.")
        }
        return issue.trackerKind.map { error.trackerMessage(for: $0) } ?? error.trackerMessage
    }
}

/// The form of an ``DontBurnCore/IssueStep``: "Finish" or "Note on" the issue
/// with Back, its title, a field for a text of several lines, which takes
/// typing at once, for a note the switch "This is a problem", and the button
/// that confirms, as ⌘Return does. Why the tracker did not take it shows
/// under the field, and the text stays. The title is the top and the button
/// the bottom, see ``PanelSection``.
struct IssueStepPage: View {
    @Bindable var step: IssueStep
    let navigation: PanelNavigation
    let section: PanelSection

    @FocusState private var isTextFocused: Bool

    var body: some View {
        switch section {
        case .top:
            PanelTitle(step.kind == .finish ? "Finish \(step.issue.key)" : "Note on \(step.issue.key)") {
                if !step.issue.title.isEmpty {
                    Text(verbatim: step.issue.title)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
            } trailing: {
                PanelBackButton(action: navigation.closeIssueStep)
            }
            // One line each, so a long title is cut and never pushes Back.
            .lineLimit(1)
        case .middle:
            VStack(alignment: .leading, spacing: 12) {
                textField
                if step.kind == .note {
                    HStack(spacing: 8) {
                        // VoiceOver reads the switch's own label.
                        Text("This is a problem")
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                        Toggle("This is a problem", isOn: $step.isProblem)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                if let error = step.error {
                    Text(verbatim: step.message(error))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.bad)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .bottom:
            Button(action: navigation.confirmIssueStep) {
                Text(step.kind == .finish ? "Finish ⌘↵" : "Add note ⌘↵")
            }
            .buttonStyle(PanelWideButtonStyle())
            .disabled(!step.canConfirm)
            .accessibilityLabel(step.kind == .finish ? "Finish" : "Add note")
        }
    }

    /// The text, over about seven lines, and it scrolls from there on. The
    /// prompt sits where the text starts, past the editor's own 5 pt.
    private var textField: some View {
        TextEditor(text: $step.text)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .focused($isTextFocused)
            .accessibilityLabel(prompt)
            .overlay(alignment: .topLeading) {
                if step.text.isEmpty {
                    Text(prompt)
                        .foregroundStyle(Color.muted)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 8)
            .frame(height: 128)
            .background(Color.sunken, in: .rect(cornerRadius: 8))
            .onAppear {
                // A turn later, once the field is in the window, as the picker's own field.
                Task { isTextFocused = true }
            }
    }

    private var prompt: LocalizedStringKey {
        step.kind == .finish ? "How it was solved, if you like" : "What to keep"
    }
}

/// What the main page says of the issue of the latest block, under its rows
/// and actions, so these keep their places: what was said of it last, with
/// "Reopen" for one that was finished, and, once the block ended, "Finish"
/// and "Note…" until the next block starts. While the block runs, its issue
/// page has the two. Nothing for an issue whose tracker takes neither, see
/// ``DontBurnCore/IssueSteps/offers(for:)``. Above them, whatever block runs,
/// what a tracker did not take, see ``DontBurnCore/IssueSteps/missed``.
struct IssueStepLines: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    /// The sessions, whose trackers the forms reach.
    let sessions: SessionColumn

    var body: some View {
        let steps = navigation.issueSteps
        let block = countdown.latestBlock
        let taken = block.flatMap(steps.taken(on:))
        let offers = countdown.state.hasBlock ? [] : block.map(steps.offers(for:)) ?? []
        // One part of the panel, or none, so no empty part takes its spacing.
        if !steps.missed.isEmpty || taken != nil || !offers.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(steps.missed) { step in
                    MissedStepLine(step: step) { navigation.openMissedStep(step) }
                }
                if let taken {
                    TakenStepLine(step: taken)
                }
                if !offers.isEmpty, let block, let issue = block.issueLink?.issue {
                    HStack(spacing: 8) {
                        ForEach(offers, id: \.self) { kind in
                            Button {
                                navigation.openIssueStep(kind, for: block, sessions: sessions)
                            } label: {
                                StartRow(key: nil, isGhost: true) {
                                    Text(kind == .finish ? "Finish \(issue.key)…" : "Note…")
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .fixedSize(horizontal: kind == .note, vertical: false)
                            .accessibilityLabel(
                                kind == .finish ? "Finish \(issue.key), \(issue.title)" : "Note on \(issue.key)",
                            )
                        }
                    }
                }
            }
        }
    }
}

/// The line of a step its tracker did not take, with why under it. A click
/// opens its form, with what he typed.
private struct MissedStepLine: View {
    let step: IssueStep
    let open: () -> Void

    var body: some View {
        PlanStartLine(
            title: Text(verbatim: step.notSaid), times: nil, label: Text("\(step.notSaid). Open"), action: "Open",
            undo: open,
        )
        if let error = step.error {
            Text(verbatim: step.message(error))
                .font(.system(size: 12))
                .foregroundStyle(Color.bad)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The one line that tells what was said last. For an issue that was
/// finished, a click puts it back in progress, and why that failed shows under it.
private struct TakenStepLine: View {
    let step: IssueStep

    var body: some View {
        if step.isFinished {
            PlanStartLine(
                title: Text(verbatim: step.said), times: nil, label: Text("\(step.said). Reopen"), action: "Reopen",
            ) {
                // Not the view's task: once asked for, it goes back, also when the panel closes.
                Task { await step.reopen() }
            }
            .disabled(step.isReopening)
            if let error = step.reopenError {
                Text(verbatim: step.message(error))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(verbatim: step.said)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
    }
}

#if DEBUG
/// The form of `kind` for a sample task, with `text` in its field.
@MainActor
private func previewStep(_ kind: IssueStep.Kind, _ text: String) -> IssueStep {
    let step = IssueStep(
        kind: kind, issue: Issue(trackerKind: .tasksApp, key: "T-42", title: "Order history shows the wrong currency"),
        block: UUID(), tracker: .success(SampleData.tracker(for: .tasksApp)),
    )
    step.text = text
    return step
}

#Preview("Finish and note") {
    let steps = [previewStep(.finish, ""), previewStep(.note, "Two orders from December are still wrong.")]
    return HStack(alignment: .top, spacing: 20) {
        ForEach(steps, id: \.kind) { step in
            VStack(alignment: .leading, spacing: 20) {
                IssueStepPage(step: step, navigation: PanelNavigation(), section: .top)
                IssueStepPage(step: step, navigation: PanelNavigation(), section: .middle)
                IssueStepPage(step: step, navigation: PanelNavigation(), section: .bottom)
            }
            .padding(20)
            .frame(width: 328)
            .panelSurface()
        }
    }
    .padding(20)
}
#endif
