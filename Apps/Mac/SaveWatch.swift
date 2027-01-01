import DontBurnCore
import Foundation
import SwiftData

/// Tells of the saves of one context that changed something that matters.
///
/// What a save changes is only known before it, and is only in the store
/// after it, so it looks before and tells after. A save it could not look at
/// counts as one that matters. It serves what lives as long as the app, so
/// it never stops watching.
@MainActor
final class SaveWatch {
    private let context: ModelContext
    private let matters: @MainActor (any PersistentModel) -> Bool
    private let onSave: @MainActor () -> Void
    /// Whether the save under way was looked at and changes nothing that matters.
    private var isBeside = false

    /// Calls `onSave` after each save of `context`, which belongs to the main
    /// thread, that added, changed or deleted a model that `matters`.
    init(
        _ context: ModelContext, for matters: @escaping @MainActor (any PersistentModel) -> Bool,
        onSave: @escaping @MainActor () -> Void,
    ) {
        self.context = context
        self.matters = matters
        self.onSave = onSave
        let center = NotificationCenter.default
        // The main context saves on the main thread, and tells it there.
        center.addObserver(forName: ModelContext.willSave, object: context, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        center.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.tell() }
        }
    }

    private func look() {
        let models = context.modelsToSave
        isBeside = !models.isEmpty && !models.contains(where: matters)
    }

    private func tell() {
        defer { isBeside = false }
        if !isBeside {
            onSave()
        }
    }
}
