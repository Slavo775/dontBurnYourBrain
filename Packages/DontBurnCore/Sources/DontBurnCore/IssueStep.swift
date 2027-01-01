import Foundation
import Observation

/// A note on an issue, see ``TrackerCapability/addNote``.
public struct IssueNote: Equatable, Sendable {
    /// The longest text, in UTF-16 code units, which the Tasks app takes whole.
    public static let limit = 20000

    /// What it says, over one line or more.
    public let text: String
    /// Whether it says that something went wrong.
    public let isProblem: Bool

    /// A note that says `text`, trimmed, about a problem or not.
    public init(text: String, isProblem: Bool) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isProblem = isProblem
    }
}

/// Why a step waits for the owner once more, beside what its tracker says.
public enum IssueStepError: Error, Equatable, Sendable {
    /// The note he sent before got there after all, and he changed it since.
    case earlierIsThere
}

/// What the owner says of the issue his block is on, or was: that it is
/// done, and how it was solved, or a note, which may say that something went
/// wrong.
///
/// Nothing goes out before ``confirm()``. When that fails, what he typed
/// stays, and asked again nothing is there twice.
@MainActor
@Observable
public final class IssueStep: Identifiable {
    /// What he says of it.
    public enum Kind: CaseIterable, Sendable {
        /// It is done.
        case finish
        /// A note on it.
        case note

        /// What its tracker has to be able to do.
        public var capability: TrackerCapability {
            switch self {
            case .finish: .finishIssue
            case .note: .addNote
            }
        }
    }

    /// Where the step stands.
    public enum Progress {
        /// He types, or nothing was confirmed yet.
        case open
        /// The tracker was asked, and has not answered yet.
        case sending
        /// The tracker did not take it, for this reason.
        case failed(any Error)
        /// The tracker has it.
        case done
        /// It was finished, and he put it back in progress.
        case reopened
    }

    /// What he says of it.
    public let kind: Kind
    /// The issue.
    public let issue: Issue
    /// The identifier of the block that is on the issue, or was.
    public let block: UUID
    /// How it was solved, or what the note says. Cut to ``IssueNote/limit``.
    public var text = "" {
        didSet {
            let kept = TimeReview.capped(text, to: IssueNote.limit)
            if kept != text {
                text = kept
            }
        }
    }

    /// Whether the note says that something went wrong.
    public var isProblem = false
    /// Where the step stands.
    public private(set) var progress = Progress.open
    /// Whether the issue is on its way back in progress.
    public private(set) var isReopening = false
    /// Why "Reopen" failed, or `nil`.
    public private(set) var reopenError: (any Error)?

    /// Reaches the issue's tracker, or why it could not be made.
    @ObservationIgnored var tracker: Result<any IssueTracking, any Error>
    /// Whether he saw why the tracker did not take it, see ``IssueSteps/missed``.
    @ObservationIgnored var wasRead = false
    /// What went out with no answer the app can read, so it may be there.
    @ObservationIgnored private var lost: [IssueNote] = []

    /// A step of `kind` on `issue`, which the block `block` is on, through
    /// `tracker`, or why it could not be made.
    public init(kind: Kind, issue: Issue, block: UUID, tracker: Result<any IssueTracking, any Error>) {
        self.kind = kind
        self.issue = issue
        self.block = block
        self.tracker = tracker
    }

    /// Why the tracker did not take it, or `nil`.
    public var error: (any Error)? {
        if case let .failed(error) = progress {
            return error
        }
        return nil
    }

    /// Whether it can be confirmed: a note needs a text, finishing does not.
    public var canConfirm: Bool {
        switch progress {
        case .open, .failed: kind == .finish || !note.text.isEmpty
        case .sending, .done, .reopened: false
        }
    }

    /// Whether the tracker took it, so there is nothing more to confirm.
    public var isOver: Bool {
        switch progress {
        case .done, .reopened: true
        case .open, .sending, .failed: false
        }
    }

    /// Whether the issue is done because of it. Not once it is in progress again.
    public var isFinished: Bool {
        if kind == .finish, case .done = progress {
            return true
        }
        return false
    }

    /// Tells the tracker what he typed. Does nothing when it can't be confirmed.
    public func confirm() async {
        guard canConfirm else { return }
        progress = .sending
        // As he confirmed it, since the field takes typing while the tracker answers.
        let note = note
        do {
            let tracker = try tracker.get()
            switch kind {
            case .finish: try await tracker.finishIssue(issue.key, solution: note.text, insteadOf: lost.map(\.text))
            case .note: try await add(note, to: tracker)
            }
            lost = []
            progress = .done
        } catch {
            if let known = error as? IssueTrackerError, [.noAnswer, .unexpectedResponse].contains(known) {
                lost.append(note)
            }
            progress = .failed(error)
        }
    }

    /// Adds `note`, unless it went out before and only its answer was lost.
    /// When that one is there and he changed it since, it is his to say
    /// whether the new one goes beside it, as a note there can't be changed.
    private func add(_ note: IssueNote, to tracker: any IssueTracking) async throws {
        for sent in lost {
            guard try await tracker.holdsNote(sent, on: issue.key) else { continue }
            lost = []
            guard sent == note else { throw IssueStepError.earlierIsThere }
            return
        }
        try await tracker.addNote(note, to: issue.key)
    }

    /// Puts an issue that was finished here back in progress.
    public func reopen() async {
        guard isFinished, !isReopening else { return }
        isReopening = true
        reopenError = nil
        do {
            try await tracker.get().reopenIssue(issue.key)
            progress = .reopened
        } catch {
            reopenError = error
        }
        isReopening = false
    }

    private var note: IssueNote {
        IssueNote(text: text, isProblem: isProblem)
    }
}
