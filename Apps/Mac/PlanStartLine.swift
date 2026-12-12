import DontBurnCore
import SwiftUI

/// The line at the top of the panel's main page while a block the plan
/// started by itself runs, for 5 minutes from its start: what started, and
/// Undo. A quiet outlined row, as an answer of the question about time away
/// is, and a line parts it from the block, as the question's does. Two short
/// lines inside it, so both times stay whole in a 12-hour clock too. It takes
/// clicks only and no key, so every key of the panel keeps its meaning, and
/// VoiceOver reads it as one button.
struct PlanStartLine: View {
    /// When the block started.
    let start: Date
    /// When it ends, with no pause.
    let end: Date
    /// Undoes the start.
    let undo: () -> Void

    var body: some View {
        Button(action: undo) {
            StartRow(key: nil, isGhost: true) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Started by the plan")
                        .fontWeight(.medium)
                    Text("\(timeOfDay(start)) to \(timeOfDay(end))")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        .monospacedDigit()
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                // Where a page shows a key, as an answer's effect stands.
                Text("Undo")
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Started by the plan, \(timeOfDay(start)) to \(timeOfDay(end)). Undo"))
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) {
            Color.line.frame(height: 1)
        }
    }
}

#Preview("Started by the plan") {
    let start = Date(timeIntervalSince1970: 1_768_464_000)
    PlanStartLine(start: start, end: start.addingTimeInterval(2 * 60 * 60)) {}
        .padding(20)
        .frame(width: 328)
}
