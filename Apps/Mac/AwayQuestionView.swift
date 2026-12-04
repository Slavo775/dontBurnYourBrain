import DontBurnCore
import SwiftUI

/// The question about time away at the top of the panel: how long, and four
/// answers, drawn like a page such as "Break for": a title, then rows.
///
/// It waits on the panel's main page, while a block runs and after it ran out,
/// until he answers or acts on the timer. The rows are outlined, quieter than
/// the block's actions, and say what each answer does where a page shows a
/// key: the question has no keys of its own, so P, B, +, S and E keep acting
/// on the block. A line parts it from the block, as the footer's line does.
struct AwayQuestionView: View {
    let away: TimeAway
    let countdown: Countdown

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Away for \(blockLength(away.minutes))")
                    .font(.system(size: 15, weight: .semibold))
                Text("Was it work?")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
            .padding(.bottom, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Away for \(spokenLength). Was it work?")
            .accessibilityAddTraits(.isHeader)

            row("Work", effect: "nothing changes", answer: .work)
            row("Meeting", effect: "becomes a meeting", answer: .meeting)
            row("Break", effect: "becomes a break", answer: .break)
            row("Discard", effect: "cut out like a pause", answer: .discard)
        }
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) {
            Color.line.frame(height: 1)
        }
    }

    /// One answer: its word, and what it does to the entries, muted, at the row's end.
    private func row(_ title: LocalizedStringKey, effect: LocalizedStringKey, answer: AwayAnswer) -> some View {
        Button {
            countdown.answer(answer)
        } label: {
            StartRow(key: nil, isGhost: true) {
                Text(title)
                    .fontWeight(.semibold)
                Spacer(minLength: 8)
                Text(effect)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    /// The length for VoiceOver in words, such as "1 hour, 30 minutes", since "min" reads poorly.
    private var spokenLength: String {
        Duration.seconds(away.minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }
}
