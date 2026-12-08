import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The question about time away at the top of the panel: how long, and four
/// answers, drawn like a page such as "Break for": a title, then rows.
///
/// It waits on the panel's main page, while a block runs and after it ran out,
/// until he answers or acts on the timer. The rows are outlined, quieter than
/// the block's actions, and say what each answer does where a page shows a
/// key: the question has no keys of its own, so P, B, +, S and E keep acting
/// on the block. A line parts it from the block, as the footer's line does.
///
/// When the time away overlaps a meeting that counts and is not taken, the
/// question names it and lists Meeting first, and Meeting takes it. With no
/// calendar it asks as before.
struct AwayQuestionView: View {
    let away: TimeAway
    let countdown: Countdown

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        let meeting = meeting
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Away for \(blockLength(away.minutes))")
                    .font(.system(size: 15, weight: .semibold))
                line(meeting)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
                    // A long title is cut in its middle, so "was in your calendar" stays.
                    .truncationMode(.middle)
            }
            .padding(.bottom, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Away for \(spokenLength). \(line(meeting))")
            .accessibilityAddTraits(.isHeader)

            if meeting != nil {
                row("Meeting", effect: "becomes a meeting", answer: .meeting, meeting: meeting)
            }
            row("Work", effect: "nothing changes", answer: .work, meeting: meeting)
            if meeting == nil {
                row("Meeting", effect: "becomes a meeting", answer: .meeting, meeting: nil)
            }
            row("Break", effect: "becomes a break", answer: .break, meeting: meeting)
            row("Discard", effect: "cut out like a pause", answer: .discard, meeting: meeting)
        }
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) {
            Color.line.frame(height: 1)
        }
    }

    /// The meeting the time away overlaps, or `nil` with none, or once the
    /// reason it could not be read is logged.
    private var meeting: CalendarEvent? {
        guard let context = countdown.context, let today = countdown.dayOff.counted(calendars?.today) else {
            return nil
        }
        do {
            return try TimerEngine(context: context).meeting(during: away, in: today)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "away")
                .error("Could not read the meeting during the time away: \(error.localizedDescription)")
            return nil
        }
    }

    /// The muted line: the meeting it overlaps, or the question alone.
    private func line(_ meeting: CalendarEvent?) -> Text {
        meeting.map { Text("\($0.title.shownName) was in your calendar") } ?? Text("Was it work?")
    }

    private func row(
        _ title: LocalizedStringKey, effect: LocalizedStringKey, answer: AwayAnswer, meeting: CalendarEvent?,
    ) -> some View {
        QuestionRow(title: title, effect: effect) {
            if let meeting {
                countdown.answer(answer, naming: meeting, in: calendars?.choices.workspaceID(of: meeting))
            } else {
                countdown.answer(answer)
            }
        }
    }

    /// The length for VoiceOver in words, such as "1 hour, 30 minutes", since "min" reads poorly.
    private var spokenLength: String {
        Duration.seconds(away.minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }
}

/// One answer to a question in the panel: its word, and what it does to the
/// entries, muted, at the row's end. Outlined, with no key.
struct QuestionRow: View {
    let title: LocalizedStringKey
    let effect: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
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
}
