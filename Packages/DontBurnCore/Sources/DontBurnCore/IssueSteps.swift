import Foundation
import Observation

/// What the panel offers to say of the issue of a block, the form that is
/// open for it, and what was said last, see ``IssueStep``.
///
/// The steps are offered for the running block, and for the one that ended
/// last until the next one starts, see ``TimerEngine/latestBlock()``. All of
/// it is kept in memory.
@MainActor
@Observable
public final class IssueSteps {
    /// The step whose form shows, or `nil`.
    public private(set) var open: IssueStep?
    /// The steps their tracker did not take, the latest last. Each keeps what
    /// he typed and why it failed. The answer can come after he left the form,
    /// or closed the panel, and when another block runs by then, no form is
    /// offered for the issue any more. So the main page tells of each, and
    /// its form opens from there, until the tracker has it, or the panel opens
    /// again after he read why.
    public private(set) var missed: [IssueStep] = []
    /// The step that was taken last, or `nil`.
    private var last: IssueStep?
    /// The forms he left before their tracker had them, with what he typed.
    @ObservationIgnored private var drafts: [IssueStep.Kind: IssueStep] = [:]

    /// No step was taken and no form shows.
    public init() {}

    /// What can be said of the issue of `block`, in the order it is offered:
    /// what the tracker of its account can take. Nothing for a block with no
    /// issue or an issue of a tracker that takes neither, and nothing more
    /// once the issue was finished here.
    public func offers(for block: TimeBlock) -> [IssueStep.Kind] {
        guard let link = block.issueLink, let account = link.trackerAccount else { return [] }
        if let last, last.isFinished, last.block == block.id, last.issue.key == link.key {
            return []
        }
        return IssueStep.Kind.allCases.filter { account.kind.capabilities.contains($0.capability) }
    }

    /// What was said last of an issue of `block`, for the line that tells
    /// it, or `nil`.
    public func taken(on block: TimeBlock) -> IssueStep? {
        last.flatMap { $0.block == block.id ? $0 : nil }
    }

    /// Opens the form of `kind` for the issue of `block`, which `tracker`
    /// reaches, given its account. A form he left shows again as it was, with
    /// its text, and why it failed, if it did. Does nothing when `kind` is
    /// not offered.
    public func open(
        _ kind: IssueStep.Kind, for block: TimeBlock,
        tracker: (TrackerAccount) -> Result<any IssueTracking, any Error>,
    ) {
        guard offers(for: block).contains(kind), let link = block.issueLink, let account = link.trackerAccount
        else { return }
        let tracker = tracker(account)
        if let draft = drafts[kind], draft.block == block.id, draft.issue.key == link.key {
            // Made afresh, as what kept it from being reached may be mended.
            draft.tracker = tracker
            draft.wasRead = true
            open = draft
        } else {
            let step = IssueStep(kind: kind, issue: link.issue, block: block.id, tracker: tracker)
            drafts[kind] = step
            open = step
        }
    }

    /// Opens the form of `step`, one of those ``missed``, with its text and why it failed.
    public func open(missed step: IssueStep) {
        guard missed.contains(where: { $0 === step }) else { return }
        step.wasRead = true
        open = step
    }

    /// Closes the form. Nothing was said, and what he typed waits for the next time.
    public func close() {
        open = nil
    }

    /// Tells the tracker what the open form says. The form closes once the
    /// tracker has it, unless he left it before. Does nothing without a form.
    public func confirm() async {
        guard let step = open else { return }
        missed.removeAll { $0 === step }
        await step.confirm()
        guard step.isOver else {
            if step.error != nil {
                step.wasRead = open === step
                missed.append(step)
            }
            return
        }
        last = step
        if drafts[step.kind] === step {
            drafts[step.kind] = nil
        }
        if open === step {
            open = nil
        }
    }

    /// The panel opens again, on its main page. A form he left open waits with
    /// its text, and the lines he read by now are gone: that of a note, of an
    /// issue that is in progress again, and of a step whose failure he saw.
    /// That of an issue that was finished stays, with its way back. So does
    /// that of the form he left open, since the panel may have closed before
    /// the answer came.
    public func panelOpened() {
        if last?.isFinished == false {
            last = nil
        }
        open?.wasRead = false
        missed.removeAll(where: \.wasRead)
        close()
    }
}
