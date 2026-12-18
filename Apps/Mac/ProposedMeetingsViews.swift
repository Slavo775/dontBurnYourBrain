import DontBurnCore
import os
import SwiftData
import SwiftUI

// Proposed's group "Meetings": the days it reads, each meeting's row with
// Accept and Dismiss. The rules are ``DontBurnCore/ProposedMeetings``'s. A log
// names the error alone, never a meeting's title.

extension ProposedView {
    /// The meetings of `day`, under their heading, which names the issue's
    /// column as the page's header names the proposals', in two lines each
    /// when `isNarrow`, as the proposals.
    @ViewBuilder
    func meetingRows(_ day: ProposedMeetings.Day, isNarrow: Bool) -> some View {
        // Drawn as a project's heading, in a meeting row's columns.
        HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
            HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                Text("Meetings")
                    .frame(
                        minWidth: isNarrow ? 0 : ProposalColumns.meetingTitle, maxWidth: .infinity, alignment: .leading,
                    )
                    .accessibilityAddTraits(.isHeader)
                // Each row says its issue, or "no issue".
                Text("Issue")
                    .frame(minWidth: 0, maxWidth: ProposalColumns.numbers(isNarrow: isNarrow), alignment: .leading)
                    .layoutPriority(1)
                    .accessibilityHidden(true)
            }
            // A narrow row's issue ends where the row ends, under this label.
            if !isNarrow {
                Color.clear.frame(width: ProposalColumns.actions, height: 1)
            }
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.muted)
        .lineLimit(1)
        .padding(.top, 14)
        .padding(.bottom, 6)
        ForEach(day.meetings) { meeting in
            Color.line.frame(height: 1)
            MeetingProposalRow(meeting: meeting, isNarrow: isNarrow) { monitor.dismiss(meeting) }
        }
    }

    /// The days with meetings offered at `now`, each with the issue its
    /// calendar names as the choices stand, so a change in Settings or the
    /// new-month prompt shows at once, or none once the reason they could
    /// not be read is logged.
    func meetings(at now: Date) -> [ProposedMeetings.Day] {
        do {
            return try ProposedMeetings(
                meetingDays, choices: calendars?.choices ?? CalendarChoices([]), log: monitor.agentTime,
                in: context, now: now, calendar: .current, keepsTime: { trackers?.keepsTime($0) == true },
            ).days
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not read the meetings to propose: \(error.localizedDescription)")
            return []
        }
    }
}

/// Reads the days whose meetings Proposed offers into `days`, see
/// ``DontBurnCore/ProposedMeetings/window(at:calendar:)`` at `now`, through
/// `calendars`, which asks for nothing, and again at each reading of the
/// calendars and once the window moves, at a change of day. With no
/// calendar, none that counts, or no access, the days have no meetings, so
/// Proposed has no group.
struct ProposedMeetingDays: ViewModifier {
    let calendars: CalendarConnection?
    let now: Date
    @Binding var days: [MeetingDay]

    /// What a new reading waits for: another window, or another reading of the calendars.
    private struct Reading: Equatable {
        let window: DateInterval
        let readings: Int?
    }

    func body(content: Content) -> some View {
        let window = ProposedMeetings.window(at: now, calendar: .current)
        content.task(id: Reading(window: window, readings: calendars?.readings)) {
            guard let calendars else {
                days = []
                return
            }
            do {
                let read = try await calendars.days(in: window, calendar: .current)
                // A newer reading took over while this one waited, and writes its own days.
                guard !Task.isCancelled else { return }
                days = read
            } catch {
                guard !Task.isCancelled else { return }
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                    .error("Could not read the meetings to propose: \(error.localizedDescription)")
                days = []
            }
        }
    }
}

/// One meeting offered, in the proposals' columns: its workspace's dot,
/// its title and time in the task's, the issue the form opens with, its key
/// over its title, or "–" for none, across the numbers', then Accept, which
/// takes "Add as meeting" through the window's ``MeetingActions``, and
/// Dismiss. VoiceOver reads the title, time and issue as one sentence.
/// Narrower than ``ProposalColumns/wideFrom``, the issue moves under the
/// title, in the numbers' columns, as a proposal's numbers do.
struct MeetingProposalRow: View {
    let meeting: ProposedMeetings.Meeting
    var isNarrow = false
    let dismiss: () -> Void

    @Environment(\.meetingActions) private var meetingActions

    var body: some View {
        let event = meeting.offer.meeting
        let title = event.title.shownName
        Group {
            if isNarrow {
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                        titleAndTime(title, event)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            // The title's sentence names the issue, as in the wide row.
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isStaticText)
                            .accessibilityLabel(spoken(title, event))
                        actions(title)
                    }
                    issue
                        .frame(width: ProposalColumns.numbers(isNarrow: true), alignment: .leading)
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                    HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
                        titleAndTime(title, event)
                            .frame(minWidth: ProposalColumns.meetingTitle, maxWidth: .infinity, alignment: .leading)
                        // Laid out first, so the title keeps the task's width and the issue takes the numbers'.
                        issue
                            .frame(minWidth: 0, maxWidth: ProposalColumns.numbers(isNarrow: false), alignment: .leading)
                            .layoutPriority(1)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(spoken(title, event))
                    actions(title)
                }
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    /// The workspace's dot and the title, over the meeting's time.
    private func titleAndTime(_ title: String, _ event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                // Clear with no workspace, so every title starts at one edge.
                Circle()
                    .fill(meeting.offer.workspace?.color.color ?? .clear)
                    .frame(width: 8, height: 8)
                Text(verbatim: title)
                    .fontWeight(.semibold)
            }
            Text(verbatim: timeRange(event.start, event.end))
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .monospacedDigit()
        }
    }

    /// Accept, the row's action, and Dismiss, which stays quiet beside it.
    private func actions(_ title: String) -> some View {
        HStack(spacing: 4) {
            Button("Accept") {
                meetingActions?.take(.add, meeting.offer)
            }
            .buttonStyle(PanelButtonStyle())
            .accessibilityLabel(Text("Accept \(title)"))
            Button(action: dismiss) {
                Text("Dismiss")
                    .padding(8)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.muted)
            .accessibilityLabel(Text("Dismiss \(title)"))
        }
        .fixedSize()
        .frame(width: ProposalColumns.actions, alignment: .trailing)
    }

    /// The issue's key over its title, as the task shows a proposal's, or "–" for none.
    @ViewBuilder
    private var issue: some View {
        if let issue = meeting.issue?.issue {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: issue.key)
                if !issue.title.isEmpty {
                    Text(verbatim: issue.title)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
            }
        } else {
            Text(verbatim: "–")
                .foregroundStyle(Color.muted)
        }
    }

    /// "Acme weekly, from 9:30 to 10:00, issue ACM-412 Checkout redirect
    /// loops on the payment page", or "…, no issue".
    private func spoken(_ title: String, _ event: CalendarEvent) -> Text {
        let start = timeOfDay(event.start)
        let end = timeOfDay(event.end)
        guard let issue = meeting.issue?.issue else { return Text("\(title), from \(start) to \(end), no issue") }
        let named = issue.title.isEmpty ? issue.key : "\(issue.key) \(issue.title)"
        return Text("\(title), from \(start) to \(end), issue \(named)")
    }
}

/// The sample meetings of the days Proposed reads at `now`, with Acme team
/// counted for Acme and Globex projects for Globex, for the preview. The
/// sample history tracks the weekdays' meetings, so the weekends' show.
@MainActor
func sampleMeetingDays(in context: ModelContext, now: Date) -> [MeetingDay] {
    // A preview that cannot read the workspaces shows its meetings in no workspace, so failing is fine here.
    let workspaces = (try? context.fetch(FetchDescriptor<Workspace>())) ?? []
    let choices = CalendarChoices(zip(SampleData.calendars, ["Acme", "Globex"]).map { calendar, name in
        let workspaceID = workspaces.first { $0.name == name }?.id
        return CalendarChoice(calendarID: calendar.id, isCounted: true, workspaceID: workspaceID)
    })
    let window = ProposedMeetings.window(at: now, calendar: .current)
    return MeetingDay.days(in: window, calendar: .current, events: [], choices: choices).map { day in
        let events = SampleData.meetings(on: day.bounds.start, in: .current)
        return MeetingDay(day.bounds.start, in: .current, events: events, choices: choices)
    }
}
