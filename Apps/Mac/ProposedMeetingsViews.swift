import DontBurnCore
import os
import SwiftData
import SwiftUI

// Proposed's group "Meetings": the days it reads, each meeting's row with
// Accept and Dismiss. The rules are ``DontBurnCore/ProposedMeetings``'s. A log
// names the error alone, never a meeting's title.

extension ProposedView {
    /// The meetings of `day`, under their heading.
    @ViewBuilder
    func meetingRows(_ day: ProposedMeetings.Day) -> some View {
        // Drawn as a project's heading.
        Text("Meetings")
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
        ForEach(day.meetings) { meeting in
            Color.line.frame(height: 1)
            MeetingProposalRow(meeting: meeting) { monitor.dismiss(meeting) }
        }
    }

    /// The days with meetings offered at `now`, or none once the reason they
    /// could not be read is logged.
    func meetings(at now: Date) -> [ProposedMeetings.Day] {
        do {
            return try ProposedMeetings(
                meetingDays, log: monitor.agentTime, in: context, now: now, calendar: .current,
                keepsTime: { trackers?.keepsTime($0) == true },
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

/// One meeting offered: its workspace's dot, its title and time, the issue
/// the form opens with, or "–" for none, then Accept, which takes "Add as
/// meeting" through the window's ``MeetingActions``, and Dismiss.
struct MeetingProposalRow: View {
    let meeting: ProposedMeetings.Meeting
    let dismiss: () -> Void

    @Environment(\.meetingActions) private var meetingActions

    var body: some View {
        let event = meeting.offer.meeting
        let title = event.title.shownName
        HStack(alignment: .firstTextBaseline, spacing: ReviewColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    if let workspace = meeting.offer.workspace {
                        Circle()
                            .fill(workspace.color.color)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: title)
                        .fontWeight(.semibold)
                }
                .lineLimit(1)
                Text(verbatim: timeRange(event.start, event.end))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .monospacedDigit()
                    .accessibilityLabel(Text("From \(timeOfDay(event.start)) to \(timeOfDay(event.end))"))
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            issue
                .lineLimit(1)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            // Accept is the row's action, so Dismiss stays quiet beside it.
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
        .padding(.vertical, 10)
        .frame(minHeight: 60)
    }

    /// The issue's key and title, or "–" for none.
    @ViewBuilder
    private var issue: some View {
        if let issue = meeting.issue?.issue {
            Text(verbatim: issue.title.isEmpty ? issue.key : "\(issue.key)  \(issue.title)")
                .accessibilityLabel("Issue")
                .accessibilityValue(Text(verbatim: issue.key))
        } else {
            Text(verbatim: "–")
                .foregroundStyle(Color.muted)
                .accessibilityLabel("No issue")
        }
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
