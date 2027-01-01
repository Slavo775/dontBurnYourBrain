import Foundation
import Observation
import SwiftData

/// The comments being typed in Time review. Each is held here while he types
/// and saved once: ``pause`` after the last key, when its field is left or
/// submitted, or when something needs it now, see ``saveAll()``. Every save
/// draws the window again, so a save at every key made typing lag once a long
/// history was in the store.
///
/// The field shows what was typed until it is left, also once that is saved,
/// so a row that has not caught up yet never takes a letter back.
@MainActor
@Observable
public final class CommentDrafts {
    /// How long after the last key a comment is saved, in seconds.
    public static let pause: TimeInterval = 0.5

    /// One row on one day. Another day's row on the same issue is another.
    private struct Place: Hashable {
        let day: Date
        let row: TimeReview.RowID

        init(_ row: TimeReview.Row) {
            day = row.day
            self.row = row.id
        }
    }

    private struct Draft {
        let row: TimeReview.Row
        let text: String
        /// When it is saved unless another key comes, or `nil` once it was.
        var savesAt: Date?
    }

    private var drafts: [Place: Draft] = [:]
    @ObservationIgnored private let save: (TimeReview.Row, String) -> Void

    /// Drafts that `save` keeps in the store, each with the row it was typed over.
    public init(save: @escaping (TimeReview.Row, String) -> Void) {
        self.save = save
    }

    /// The text the comment field of `row` shows: what he typed, or the row's own.
    public func text(of row: TimeReview.Row) -> String {
        drafts[Place(row)]?.text ?? row.comment
    }

    /// When the next comment is to be saved, or `nil` when none waits.
    public var nextSave: Date? {
        drafts.values.compactMap(\.savesAt).min()
    }

    /// Takes `text` as typed over the comment of `row` at `now`, cut to what
    /// the row's tracker takes. The text the field shows already is no typing:
    /// a field writes its text back as the focus comes and goes.
    public func type(_ text: String, over row: TimeReview.Row, at now: Date) {
        let text = TimeReview.capped(text, to: row.commentLimit)
        guard text != self.text(of: row) else { return }
        drafts[Place(row)] = Draft(row: row, text: text, savesAt: now.addingTimeInterval(Self.pause))
    }

    /// Saves each comment with no key for ``pause`` by `now`.
    public func savePaused(at now: Date) {
        saveWaiting { $0 <= now }
    }

    /// Saves every comment that waits, as before a send and as the app quits.
    /// The fields go on showing what was typed. Whether there was one.
    @discardableResult
    public func saveAll() -> Bool {
        saveWaiting { _ in true }
    }

    /// Saves the comment of `row` when it waits, and shows the row's own from
    /// then on, as once its field is left or its text submitted.
    public func leave(_ row: TimeReview.Row) {
        guard let draft = drafts.removeValue(forKey: Place(row)), draft.savesAt != nil else { return }
        save(draft.row, draft.text)
    }

    /// Leaves every field, as when another day or another page shows.
    public func leaveAll() {
        saveAll()
        drafts = [:]
    }

    /// Saves the comments that wait and whose moment `isDue`. Whether there was one.
    @discardableResult
    private func saveWaiting(_ isDue: (Date) -> Bool) -> Bool {
        let due = drafts.filter { $0.value.savesAt.map(isDue) ?? false }
        for (place, draft) in due {
            // Before the save, which can ask for the texts again as it tells the window.
            drafts[place]?.savesAt = nil
            save(draft.row, draft.text)
        }
        return !due.isEmpty
    }
}

extension TimeReview.Row {
    /// The most of a comment its tracker takes, in UTF-16 code units.
    var commentLimit: Int {
        account?.kind.commentLimit ?? TimeReview.commentLimit
    }
}

public extension ModelContext {
    /// What its next save writes: the models added, changed and deleted.
    var modelsToSave: [any PersistentModel] {
        insertedModelsArray + changedModelsArray + deletedModelsArray
    }
}

public extension TimeReview {
    /// Whether a save of `models` changes no more than how the review's rows
    /// stand: his choices on them, and what the app keeps of a send. Then it
    /// changes no entry, proposal, meeting or project, so the window has only
    /// the rows that wait to count again.
    static func holdsAll(_ models: [any PersistentModel]) -> Bool {
        models.allSatisfy { $0 is ReviewChange || $0 is WorklogPush || $0 is TimeCopy }
    }
}
