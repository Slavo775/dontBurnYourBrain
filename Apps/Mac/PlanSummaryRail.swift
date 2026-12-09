import DontBurnCore
import SwiftData
import SwiftUI

/// The summary beside the timeline, the prototype's `m-rail`: "Planned 6:00
/// of 8:00" over a bar in ink, or "Day off" on a day off, then the done and
/// planned time of each workspace and of the meetings, a row each under a
/// hairline, then the planned breaks and the blocks outside the working
/// hours, and the time of the day with no plan yet. Meetings, breaks and the
/// time outside the working hours show only while there is some. Compact,
/// below a narrow timeline, the headline and that line stand left of the
/// table, so the timeline keeps its height.
struct PlanSummaryRail: View {
    let summary: DayPlan.Summary
    let isDayOff: Bool
    var isCompact = false

    /// The prototype's width of the rail, and of the table when compact.
    static let width: CGFloat = 236
    /// The width of the done and the plan column.
    static let column: CGFloat = 44

    var body: some View {
        Group {
            if isCompact {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        headline
                        unplanned
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    table
                        .frame(width: Self.width)
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    headline
                    table
                    unplanned
                }
            }
        }
        .font(.system(size: 13))
    }

    @ViewBuilder
    private var headline: some View {
        if isDayOff {
            Text("Day off")
                .fontWeight(.semibold)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Planned \(Self.clock(summary.planned)) of \(Self.clock(summary.target))")
                    .fontWeight(.semibold)
                // The prototype's `m-track`, filled in ink. The words above say the same.
                Color.sunken
                    .frame(height: 8)
                    .overlay {
                        Color.ink.scaleEffect(x: fraction, anchor: .leading)
                    }
                    .clipShape(.rect(cornerRadius: 4))
                    .accessibilityHidden(true)
            }
        }
    }

    /// How much of the target is planned, from 0 to 1.
    private var fraction: Double {
        summary.target > 0 ? min(summary.planned / summary.target, 1) : 0
    }

    private var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Text("done")
                    .frame(width: Self.column, alignment: .trailing)
                Text("plan")
                    .frame(width: Self.column, alignment: .trailing)
            }
            .font(.system(size: 12))
            .foregroundStyle(Color.muted)
            .frame(minHeight: 22)
            .accessibilityHidden(true)
            ForEach(summary.workspaces) { time in
                PlanTimeRow(
                    name: time.workspace.name.shownName, color: time.workspace.color.color, done: time.done,
                    planned: time.planned, isCompact: isCompact,
                )
            }
            if summary.meetings > 0 {
                PlanTimeRow(
                    name: String(localized: "Meetings"), color: Color.muted, done: nil, planned: summary.meetings,
                    isCompact: isCompact,
                )
            }
            if summary.breaks > 0 {
                PlanTimeRow(
                    name: String(localized: "Breaks"), color: Color.muted, done: nil, planned: summary.breaks,
                    isCompact: isCompact,
                )
            }
            if summary.outsideHours > 0 {
                PlanTimeRow(
                    name: String(localized: "Outside working hours"), color: Color.muted, done: nil,
                    planned: summary.outsideHours, isCompact: isCompact,
                )
            }
        }
        .monospacedDigit()
    }

    /// "No plan yet for 2 hours of the day.", from now to the working day's end,
    /// or nothing on a day off, which has no plan to make.
    private var unplanned: some View {
        Group {
            if isDayOff {
                EmptyView()
            } else if summary.unplanned >= 60 {
                let time = Duration.seconds(Int(summary.unplanned) / 60 * 60)
                    .formatted(.units(allowed: [.hours, .minutes], width: .wide))
                Text("No plan yet for \(time) of the day.")
            } else {
                Text("Nothing is left without a plan.")
            }
        }
        .foregroundStyle(Color.muted)
        .fixedSize(horizontal: false, vertical: true)
    }

    static func clock(_ seconds: TimeInterval) -> String {
        MenuBarLabel.hoursAndMinutes(seconds)
    }
}

/// One row of the plan's summary: the dot and what it is, its done time or
/// a dash, and its planned time or a dash, under a hairline.
struct PlanTimeRow: View {
    let name: String
    let color: Color
    let done: TimeInterval?
    let planned: TimeInterval?
    let isCompact: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(verbatim: name)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: done.map(PlanSummaryRail.clock) ?? "–")
                .frame(width: PlanSummaryRail.column, alignment: .trailing)
            Text(verbatim: planned.map(PlanSummaryRail.clock) ?? "–")
                .fontWeight(.semibold)
                .frame(width: PlanSummaryRail.column, alignment: .trailing)
        }
        .frame(minHeight: isCompact ? 28 : 34)
        .overlay(alignment: .top) {
            Color.line.frame(height: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    /// "Acme, done 2 hours, planned 1 hour, 30 minutes", or the one it has.
    private var spokenLabel: Text {
        switch (done, planned) {
        case let (done?, planned?): Text("\(name), done \(spokenTime(done)), planned \(spokenTime(planned))")
        case let (done?, nil): Text("\(name), done \(spokenTime(done))")
        case let (nil, planned?): Text("\(name), planned \(spokenTime(planned))")
        case (nil, nil): Text(verbatim: name)
        }
    }
}

/// The sample day's summary, with every sample calendar counted, or `nil` when it cannot be read.
@MainActor
private func sampleSummary(now: Date) -> DayPlan.Summary? {
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(now, in: .current, events: SampleData.meetings(on: now, in: .current), choices: counted)
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    return ModelContainer.sample.flatMap { container in
        try? PlanningDay(meetings, workingHours: .standard, in: container.mainContext, now: now).summary()
    }
}

#Preview("Beside the timeline") {
    if let summary = sampleSummary(now: Date(timeIntervalSince1970: 1_768_466_490)) {
        PlanSummaryRail(summary: summary, isDayOff: false)
            .frame(width: PlanSummaryRail.width)
            .padding()
    }
}

#Preview("Below a narrow timeline") {
    if let summary = sampleSummary(now: Date(timeIntervalSince1970: 1_768_466_490)) {
        PlanSummaryRail(summary: summary, isDayOff: false, isCompact: true)
            .frame(width: 470)
            .padding()
    }
}
