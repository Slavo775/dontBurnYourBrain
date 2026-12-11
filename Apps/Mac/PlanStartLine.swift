import DontBurnCore
import SwiftUI

/// The line at the top of the panel's main page while a block the plan
/// started by itself runs, for 5 minutes from its start: what started, and
/// Undo. A quiet outlined row, as an answer of the question about time away
/// is. It takes clicks only and no key, so every key of the panel keeps its
/// meaning, and VoiceOver reads it as one button.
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
                line
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("Undo")
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(line). Undo"))
        .accessibilityAddTraits(.isButton)
    }

    /// "Started at 10:00 by the plan, until 12:00".
    private var line: Text {
        Text("Started at \(timeOfDay(start)) by the plan, until \(timeOfDay(end))")
    }
}

#Preview("Started by the plan") {
    let start = Date(timeIntervalSince1970: 1_768_464_000)
    PlanStartLine(start: start, end: start.addingTimeInterval(2 * 60 * 60)) {}
        .padding(20)
        .frame(width: 328)
}
