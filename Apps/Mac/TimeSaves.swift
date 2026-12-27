import DontBurnCore
import SwiftData
import SwiftUI

extension View {
    /// Runs `action` after each save of `context` that can change tracked
    /// time, proposals, meetings, projects or anything else but how Time
    /// review's rows stand, see ``DontBurnCore/TimeReview/holdsAll(_:)``. So
    /// a comment typed there draws nothing again that does not show it.
    func onTimeSave(in context: ModelContext?, perform action: @escaping () -> Void) -> some View {
        modifier(TimeSaves(context: context, action: action))
    }
}

private struct TimeSaves: ViewModifier {
    let context: ModelContext?
    let action: () -> Void

    /// Whether the save under way changes only how the review's rows stand.
    @State private var isReviewOnly = false

    func body(content: Content) -> some View {
        content
            // Before the save, while the context still says what changed. The counts are read after it.
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.willSave, object: context)) { _ in
                guard let context else { return }
                let changed = context.insertedModelsArray + context.changedModelsArray + context.deletedModelsArray
                isReviewOnly = !changed.isEmpty && TimeReview.holdsAll(changed)
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
                if !isReviewOnly {
                    action()
                }
                isReviewOnly = false
            }
    }
}
