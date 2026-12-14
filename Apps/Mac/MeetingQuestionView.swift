import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The question about a meeting that ended while a block worked, at the top
/// of the panel, drawn like the question about time away: a title, a muted
/// line, and two outlined rows with no keys, so P, B, +, S and E keep acting
/// on the block.
///
/// It is there only while a meeting waits, see ``MeetingQuestion``, and with
/// no calendar never. Nothing notifies, sounds or opens for it. Meeting takes
/// the meeting, after the new-month prompt on the issue page when its
/// calendar needs the month's issue, and Not a meeting changes nothing.
/// Either way it is not asked about again, and Today still shows a meeting
/// that was not taken. Closing the prompt answers nothing.
struct MeetingQuestionView: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    /// The sessions, whose trackers the new-month prompt's picker offers.
    let sessions: SessionColumn

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        if let meeting {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: meeting.title.shownName)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    // Two lines at most, so times such as 10:30 AM never cut the question.
                    Text("In your calendar \(timeRange(meeting.start, meeting.end)). Was it a meeting?")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenTitle(meeting))
                .accessibilityAddTraits(.isHeader)

                QuestionRow(title: "Meeting", effect: "becomes a meeting") {
                    let workspaceID = calendars?.choices.workspaceID(of: meeting)
                    let prompt = MeetingsPicking.logging(
                        meeting, in: workspaceID, calendars: calendars, context: countdown.context,
                    ) { issue in
                        countdown.answer(meeting, isMeeting: true, workspaceID: workspaceID, issue: issue)
                    }
                    if let prompt {
                        navigation.openMeetingsIssuePicker(prompt, sessions: sessions)
                    }
                }
                QuestionRow(title: "Not a meeting", effect: "nothing changes") {
                    countdown.answer(meeting, isMeeting: false, workspaceID: nil)
                }
            }
            .padding(.bottom, 16)
            .overlay(alignment: .bottom) {
                Color.line.frame(height: 1)
            }
        }
    }

    /// The title and the question for VoiceOver, with the times in words
    /// rather than a dash.
    private func spokenTitle(_ meeting: CalendarEvent) -> Text {
        let from = timeOfDay(meeting.start), until = timeOfDay(meeting.end)
        return Text("\(meeting.title.shownName). In your calendar from \(from) to \(until). Was it a meeting?")
    }

    /// The meeting that waits, or `nil` with none, or once the reason it
    /// could not be read is logged.
    private var meeting: CalendarEvent? {
        guard let context = countdown.context, let today = countdown.dayOff.counted(calendars?.today) else {
            return nil
        }
        do {
            return try countdown.meetingQuestion.meeting(
                in: today, with: TimerEngine(context: context), at: countdown.now,
            )
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                .error("Could not read the meeting to ask about: \(error.localizedDescription)")
            return nil
        }
    }
}

extension Countdown {
    /// Answers the question about `meeting`: a meeting takes it now, in the
    /// workspace `workspaceID`, or with none in the block's, with `issue`,
    /// its calendar's for its month, or none, see
    /// ``TimerEngine/take(_:in:issue:note:at:)``, in one click, with its
    /// title as shown as the note, so a blank one is "Unnamed". Either way it
    /// is not asked about again. The question about time away keeps waiting.
    func answer(_ meeting: CalendarEvent, isMeeting: Bool, workspaceID: UUID?, issue: MeetingsIssue? = nil) {
        meetingQuestion.answer(meeting)
        guard isMeeting else { return }
        act("take a meeting", keepsTimeAway: true) {
            try $0.take(meeting, in: workspaceID, issue: issue, note: meeting.title.shownName, at: $1)
        }
    }

    /// Changes the entries as `answer` says about the time away that waits.
    func answer(_ answer: AwayAnswer) {
        guard let timeAway = away?.timeAway else { return }
        act("answer the question about time away") { try $0.settle(timeAway, as: answer, at: $1) }
    }

    /// Changes the entries as `answer` says about the time away that waits,
    /// which names `meeting`, whose calendar belongs to the workspace
    /// `workspaceID`, or none, and names `issue` for its month, or none.
    /// Meeting takes it, see ``TimerEngine/settle(_:as:meeting:in:issue:note:at:)``,
    /// in one click, with its title as shown as the note.
    func answer(
        _ answer: AwayAnswer, naming meeting: CalendarEvent, in workspaceID: UUID?, issue: MeetingsIssue? = nil,
    ) {
        guard let timeAway = away?.timeAway else { return }
        act("answer the question about time away") {
            try $0.settle(
                timeAway, as: answer, meeting: meeting, in: workspaceID, issue: issue,
                note: meeting.title.shownName, at: $1,
            )
        }
    }
}

#Preview("Meeting question") {
    let day = Date(timeIntervalSince1970: 1_768_466_490)
    // 11:40, so the sample meeting Acme design review ended during the block.
    let now = Calendar.current.date(bySettingHour: 11, minute: 40, second: 0, of: day) ?? day
    let container = ModelContainer.sample
    if let context = container?.mainContext {
        // A preview without the scenario still shows the panel, so failing is fine here.
        try? TimerScenario.meeting.apply(to: context, now: now)
    }
    let calendars = CalendarConnection.preview(for: container)
    let countdown = Countdown(
        container: container, fixedTime: now, meetingQuestion: TimerScenario.meeting.meetingQuestion(at: now),
    )
    return CompactPanelView(countdown: countdown, navigation: PanelNavigation(), needsYou: .preview(.empty))
        .environment(calendars)
        .task {
            // A preview that cannot read them asks nothing, so failing is fine here.
            try? await calendars?.reload()
        }
}
