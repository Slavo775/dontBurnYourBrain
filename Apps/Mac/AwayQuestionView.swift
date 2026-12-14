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
/// question names it and lists Meeting first, and Meeting takes it, after the
/// new-month prompt on the issue page when its calendar needs the month's
/// issue. Closing the prompt answers nothing. With no calendar it asks as
/// before. The answers sit two by two when the panel would pass its cap, see
/// ``PanelFit``.
struct AwayQuestionView: View {
    let away: TimeAway
    let countdown: Countdown
    let navigation: PanelNavigation
    /// The sessions, whose trackers the new-month prompt's picker offers.
    let sessions: SessionColumn

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(\.panelFit) private var fit

    /// An answer: its word, what it does, and the answer itself.
    private struct Answer {
        let title: LocalizedStringKey
        let effect: LocalizedStringKey
        let answer: AwayAnswer
    }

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

            let answers = answers(meeting)
            PanelRows(count: answers.count, inPairs: fit.pairsAnswers) { position in
                let answer = answers[position]
                row(answer.title, effect: answer.effect, answer: answer.answer, meeting: meeting)
            }
            .panelRows(\.answers, count: answers.count, height: QuestionRow.height, spacing: 8)
        }
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) {
            Color.line.frame(height: 1)
        }
    }

    /// The four answers, Meeting first when the time away overlaps `meeting`.
    private func answers(_ meeting: CalendarEvent?) -> [Answer] {
        let work = Answer(title: "Work", effect: "nothing changes", answer: .work)
        let asMeeting = Answer(title: "Meeting", effect: "becomes a meeting", answer: .meeting)
        return (meeting == nil ? [work, asMeeting] : [asMeeting, work]) + [
            Answer(title: "Break", effect: "becomes a break", answer: .break),
            Answer(title: "Discard", effect: "cut out like a pause", answer: .discard),
        ]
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
        QuestionRow(title: title, effect: effect, isTile: fit.pairsAnswers) {
            guard let meeting else { return countdown.answer(answer) }
            let workspaceID = calendars?.choices.workspaceID(of: meeting)
            guard answer.logsMeeting else { return countdown.answer(answer, naming: meeting, in: workspaceID) }
            let prompt = MeetingsPicking.logging(
                meeting, in: workspaceID, calendars: calendars, context: countdown.context,
            ) { issue in
                countdown.answer(answer, naming: meeting, in: workspaceID, issue: issue)
            }
            if let prompt {
                navigation.openMeetingsIssuePicker(prompt, sessions: sessions)
            }
        }
    }

    /// The length for VoiceOver in words, such as "1 hour, 30 minutes", since "min" reads poorly.
    private var spokenLength: String {
        Duration.seconds(away.minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }
}

/// One answer to a question in the panel: its word, and what it does to the
/// entries, muted, at the row's end. Outlined, with no key. As a tile, while
/// the answers sit two by two, the word sits over what it does, centred, as
/// the prototype's `m-quick two`, and as tall as the row.
struct QuestionRow: View {
    /// How tall it is: an outlined ``StartRow``, and its tile too.
    static let height: CGFloat = 44

    let title: LocalizedStringKey
    let effect: LocalizedStringKey
    var isTile = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isTile {
                VStack(spacing: 1) {
                    Text(title)
                        .fontWeight(.semibold)
                    Text(effect)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: Self.height)
                .startRowSurface(isGhost: true)
            } else {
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
        }
        .buttonStyle(.plain)
    }
}
