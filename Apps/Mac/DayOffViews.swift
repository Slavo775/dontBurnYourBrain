import DontBurnCore
import os
import SwiftData
import SwiftUI

// A day off in the panel and in Today. Each part reads ``DayOff`` and is
// left out while nothing is off, so with no Out of office entry and no day
// off by hand nothing here shows. Out of office titles are never shown or logged.

/// How `off` reads on a workspace's row: "Out of office all day", "Out of
/// office until 13:00", "Out of office for the rest of the day" or "Out of
/// office from 14:00". A day off by hand reads the same.
func outOfOfficeText(_ off: WorkspaceOff) -> String {
    switch off {
    case .allDay: String(localized: "Out of office all day")
    case let .until(end): String(localized: "Out of office until \(timeOfDay(end))")
    case .restOfDay: String(localized: "Out of office for the rest of the day")
    case let .from(start): String(localized: "Out of office from \(timeOfDay(start))")
    }
}

/// The title of a row that takes a day off or takes it back, such as "Take
/// today off for Globex", or `nil` for any other action.
func dayOffTitle(_ action: BarAction) -> String? {
    switch action {
    case .takeDayOff(nil): String(localized: "Take today off")
    case let .takeDayOff(workspace?): String(localized: "Take today off for \(workspace.name.shownName)")
    case .takeBackDayOff(nil): String(localized: "Take back today off")
    case let .takeBackDayOff(workspace?): String(localized: "Take back today off for \(workspace.name.shownName)")
    default: nil
    }
}

extension DayOff {
    /// `today` without the meetings of a workspace that is off, once this
    /// day off was read for the same day, otherwise `today` as it is.
    func counted(_ today: MeetingDay?) -> MeetingDay? {
        guard let today else { return nil }
        return meetings?.bounds == today.bounds ? meetings : today
    }
}

/// The question before a start for a workspace that is off, in place of the
/// page the start came from: "Start Globex anyway?", how it is off, and
/// Start anyway on Return. Back, or Escape, goes back, and nothing starts.
struct ConfirmStartView: View {
    let pending: PanelNavigation.PendingStart
    let countdown: Countdown
    let navigation: PanelNavigation

    var body: some View {
        PanelTitle("Start \(pending.workspace.name.shownName) anyway?") {
            Text(outOfOfficeText(pending.off))
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .lineLimit(1)
        } trailing: {
            PanelBackButton { navigation.cancelStart() }
        }
        Text("The time off stays in History, marked as worked anyway.")
            .font(.system(size: 12))
            .foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
        Button {
            navigation.confirmStart(with: countdown)
        } label: {
            StartRow(key: nil, isDefault: true) {
                WorkspaceDot(color: pending.workspace.color)
                Text("Start anyway")
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.plain)
    }
}

/// The panel on a day off with nothing running, in place of the quick start
/// list: "Day off", who is off, "No reminders today", and "Start a block
/// anyway" on ⌘N, which opens the custom block form and asks nothing more.
/// The number keys still start a workspace, asking first for one that is off.
struct DayOffPart: View {
    let countdown: Countdown
    let navigation: PanelNavigation

    var body: some View {
        PanelTitle("Day off") {
            Text(who)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .lineLimit(1)
        } trailing: {
            ExpandButton(navigation: navigation)
        }
        VStack(alignment: .leading, spacing: 2) {
            Text("No reminders today")
                .fontWeight(.semibold)
            Text("Nothing else is planned, so untracked time is not counted.")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sunken, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        Button {
            navigation.openCustomBlock(countdown.workspaces, anyway: true)
        } label: {
            StartRow(key: "⌘N", isGhost: true) {
                Text("Start a block anyway")
                    .fontWeight(.semibold)
            }
        }
        .buttonStyle(.plain)
    }

    /// Who is off: "You took the day off" while a day off by hand takes every
    /// workspace, otherwise "Out of office: Acme and Globex".
    private var who: String {
        let bands = countdown.dayOff.bands(of: countdown.workspaces)
        if bands.contains(where: { $0.workspace == nil }) {
            return String(localized: "You took the day off")
        }
        let names = bands.compactMap { $0.workspace?.name.shownName }.formatted(.list(type: .and))
        return String(localized: "Out of office: \(names)")
    }
}

/// Today's bands above the timeline or the list: "Globex is out of office
/// all day", one per workspace that is off and one for a day off of every
/// workspace, each with "Work anyway". That marks the band's time off worked
/// anyway, so it is off no longer, and starts nothing. Nothing while no
/// workspace is off.
struct TimeOffBands: View {
    let context: ModelContext
    let now: Date
    /// The active workspaces, in their order.
    let workspaces: [Workspace]
    let onChange: () -> Void

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        if let dayOff, case let bands = dayOff.bands(of: workspaces), !bands.isEmpty {
            VStack(spacing: 8) {
                ForEach(bands) { band in
                    HStack(spacing: 10) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .foregroundStyle(band.workspace?.color.color ?? Color.muted)
                            .accessibilityHidden(true)
                        Text(Self.text(of: band))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Work anyway") {
                            workAnyway(dayOff.marksWorkedAnyway(for: band.workspace?.id))
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(Color.sunken, in: .rect(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }

    /// Today's time off at `now`, or `nil` once the reason it could not be read is logged.
    private var dayOff: DayOff? {
        do {
            return try DayOff(calendars?.today, in: context, now: now, calendar: .current)
        } catch {
            Self.log.error("Could not read today's time off: \(error.localizedDescription)")
            return nil
        }
    }

    /// Marks each of `marks` worked anyway, then tells the countdown.
    private func workAnyway(_ marks: [TimeOffMark]) {
        let planner = TimeOffPlanner(context: context)
        for mark in marks {
            do {
                try planner.markWorkedAnyway(mark)
            } catch {
                Self.log.error("Could not mark time off worked anyway: \(error.localizedDescription)")
            }
        }
        onChange()
    }

    /// "Globex is out of office all day", or "Every workspace is out of office all day".
    private static func text(of band: DayOff.Band) -> String {
        let name = band.workspace?.name.shownName ?? String(localized: "Every workspace")
        return switch band.off {
        case .allDay: String(localized: "\(name) is out of office all day")
        case let .until(end): String(localized: "\(name) is out of office until \(timeOfDay(end))")
        case .restOfDay: String(localized: "\(name) is out of office for the rest of the day")
        case let .from(start): String(localized: "\(name) is out of office from \(timeOfDay(start))")
        }
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "timeOff")
}
