import DontBurnCore
import os
import SwiftData
import SwiftUI

// A day off in the panel and in Today. Each part reads ``DayOff`` and is
// left out while nothing is off, so with no Out of office entry and no day
// off by hand nothing here shows. Out of office titles are never shown or logged.

/// The prototype's `i-away`, a door with an arrow out: the menu bar's Off,
/// the Day off page, Today's bands, History's marks and the command bar.
let awaySymbol = "rectangle.portrait.and.arrow.right"

/// The prototype's hatching for time off: stripes at 135°, 5 pt of `color`
/// at 17 % and 5 pt at 6 % over the surface. It means "not working time"
/// wherever it shows, and words beside it always say so too.
struct Hatching: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let whole = Path(CGRect(origin: .zero, size: size))
            context.fill(whole, with: .color(Color.surface))
            context.fill(whole, with: .color(color.opacity(0.06)))
            // Stripes along x + y = c, 10 pt apart and 5 pt wide across them.
            let step = 10 * 2.squareRoot(), width = step / 2, height = size.height
            var stripes = Path()
            var start: CGFloat = 0
            while start < size.width + height {
                stripes.addLines([
                    CGPoint(x: start, y: 0), CGPoint(x: start + width, y: 0),
                    CGPoint(x: start + width - height, y: height), CGPoint(x: start - height, y: height),
                ])
                stripes.closeSubpath()
                start += step
            }
            // 11.7 % over the 6 % mixes to the prototype's 17 %.
            context.fill(stripes, with: .color(color.opacity(0.117)))
        }
        .accessibilityHidden(true)
    }
}

/// `text`, with its strong part in ink and the rest muted, as the
/// prototype's `m-ooo` writes "**Globex is out of office** all day".
func strongInInk(_ text: AttributedString) -> AttributedString {
    var text = text
    for run in text.runs {
        let isStrong = run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
        text[run.range].foregroundColor = isStrong ? Color.ink : Color.muted
    }
    return text
}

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

/// When `time` is off on `day`, in words: "until 13:00" when it starts
/// with the day, "from 14:00" when it ends with it, otherwise "from 9:00
/// until 13:00".
func offHoursText(_ time: DateInterval, in day: DateInterval) -> String {
    if time.start <= day.start {
        return String(localized: "until \(timeOfDay(time.end))")
    }
    if time.end >= day.end {
        return String(localized: "from \(timeOfDay(time.start))")
    }
    return String(localized: "from \(timeOfDay(time.start)) until \(timeOfDay(time.end))")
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
/// Start anyway is the bottom, see ``PanelSection``, so the row Return
/// starts stays in view under the panel's cap.
struct ConfirmStartView: View {
    let pending: PanelNavigation.PendingStart
    let countdown: Countdown
    let navigation: PanelNavigation
    let section: PanelSection

    var body: some View {
        if section == .top {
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
        } else if section == .bottom {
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
}

/// The panel on a day off with nothing running, in place of the quick start list: "Day off", who is off,
/// "No reminders today", and "Start a block anyway" on ⌘N, which opens the custom block form and asks
/// nothing more. The title is the top, and the rest the middle, see ``PanelSection``.
/// The number keys still start a workspace, asking first for one that is off.
struct DayOffPart: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    let section: PanelSection

    var body: some View {
        if section == .top {
            title
        } else if section == .middle {
            offer
        }
    }

    private var title: some View {
        // The prototype's `m-awayic` tile beside the title.
        HStack(spacing: 10) {
            Image(systemName: awaySymbol)
                .font(.system(size: 15))
                .foregroundStyle(Color.muted)
                .frame(width: 36, height: 36)
                .background(Color.sunken, in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            PanelTitle("Day off") {
                Text(who)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    // Three names wrap rather than lose one.
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } trailing: {
                ExpandButton(navigation: navigation)
            }
        }
    }

    @ViewBuilder private var offer: some View {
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

    /// Who is off, as the prototype says it: "You took the day off" while a
    /// day off by hand takes every workspace, otherwise "Globex is out of
    /// office" or "Acme and Globex are out of office".
    private var who: String {
        let bands = countdown.dayOff.bands(of: countdown.workspaces)
        if bands.contains(where: { $0.workspace == nil }) {
            return String(localized: "You took the day off")
        }
        let names = bands.compactMap { $0.workspace?.name.shownName }
        guard names.count > 1 else {
            return names.first.map { String(localized: "\($0) is out of office") } ?? ""
        }
        return String(localized: "\(names.formatted(.list(type: .and))) are out of office")
    }
}

/// Today's bands above the timeline or the list: "Globex is out of office
/// all day", one per workspace that is off and one for a day off of every
/// workspace, each with "Work anyway". That marks the band's time off worked
/// anyway through the countdown, so it is off no longer, and starts nothing.
/// Nothing while no workspace is off. A later day that Today plans shows its
/// bands as they stand at its start, with no button.
struct TimeOffBands: View {
    let context: ModelContext
    let now: Date
    /// The active workspaces, in their order.
    let workspaces: [Workspace]
    /// The room on the left: past the hours' gutter over the timeline, so
    /// the bands line up with its items, as the prototype draws them.
    var leading: CGFloat = 20
    /// The later day Today plans, with its meetings, or `nil` for today.
    var laterDay: MeetingDay?

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?
    @Environment(Countdown.self) private var countdown: Countdown?

    var body: some View {
        if let dayOff, case let bands = dayOff.bands(of: workspaces), !bands.isEmpty {
            VStack(spacing: 8) {
                ForEach(bands) { band in
                    TimeOffBand(color: band.workspace?.color.color ?? Color.muted, text: Self.text(of: band)) {
                        // Working anyway is about now, so a later day has no button.
                        if laterDay == nil {
                            Button("Work anyway") {
                                countdown?.markWorkedAnyway(dayOff.marksWorkedAnyway(for: band.workspace?.id))
                            }
                            .buttonStyle(PanelButtonStyle(isOnSurface: true))
                        }
                    }
                }
            }
            .padding(.leading, leading)
            .padding(.trailing, 28)
            .padding(.vertical, 8)
        }
    }

    /// Today's time off at `now`: the countdown's when it was read at that
    /// moment, as with a fixed clock, otherwise read again. Either way the
    /// bands follow the countdown, so "Work anyway" takes its band away at
    /// once, also at a fixed time, which redraws nothing by itself. `nil`
    /// once the reason it could not be read is logged.
    private var dayOff: DayOff? {
        if laterDay == nil, let countdown, countdown.dayOff.now == now {
            return countdown.dayOff
        }
        do {
            // A later day is read as at its start, so its time off reads "all day", "until" or "from".
            return try DayOff(
                laterDay ?? calendars?.today, in: context, now: laterDay?.bounds.start ?? now, calendar: .current,
                workingHours: countdown?.workingHours.hours ?? .standard,
            )
        } catch {
            Self.log.error("Could not read today's time off: \(error.localizedDescription)")
            return nil
        }
    }

    /// "**Globex is out of office** all day", or "**Every workspace is out of office** all day".
    private static func text(of band: DayOff.Band) -> AttributedString {
        let name = band.workspace?.name.shownName ?? String(localized: "Every workspace")
        return switch band.off {
        case .allDay: AttributedString(localized: "**\(name) is out of office** all day")
        case let .until(end): AttributedString(localized: "**\(name) is out of office** until \(timeOfDay(end))")
        case .restOfDay: AttributedString(localized: "**\(name) is out of office** for the rest of the day")
        case let .from(start): AttributedString(localized: "**\(name) is out of office** from \(timeOfDay(start))")
        }
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "timeOff")
}

/// One band of time off, as the prototype's `m-ooo`: hatched in `color`,
/// with a 4 pt bar of it on the left, the away icon, the words with their
/// strong part in ink, and `action` at the end. Today's bands and a day in
/// History use it.
struct TimeOffBand<Action: View>: View {
    let color: Color
    let text: AttributedString
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: awaySymbol)
                .font(.system(size: 15))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(strongInInk(text))
                .frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .font(.system(size: 12.5))
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .background { Hatching(color: color) }
        .overlay(alignment: .leading) { color.frame(width: 4) }
        .clipShape(.rect(cornerRadius: 8))
    }
}

/// A workspace's time off of part of the day on Today's timeline, an item
/// of its own, drawn as a meeting that is not counted (the prototype's
/// `b.off`): hatched in the workspace's colour, with a 4 pt bar of it, and
/// "Globex out of office until 13:00" muted. Never a meeting, never time
/// worked, never "Add as meeting".
struct OffHoursView: View {
    let off: DayTimeline.OffHours
    /// The day, from its midnight to the next.
    let day: DateInterval
    let height: CGFloat

    var body: some View {
        let color = off.workspace?.color.color ?? Color.muted
        let name = off.workspace?.name.shownName ?? String(localized: "Every workspace")
        let hours = offHoursText(DateInterval(start: off.start, end: off.end), in: day)
        // Centred while short, as a timeline item is.
        let isCentred = height < 32
        ZStack(alignment: isCentred ? .leading : .topLeading) {
            Hatching(color: color)
            if height >= 14 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(name) out of office")
                        .fontWeight(.medium)
                        .layoutPriority(1)
                    Text(verbatim: hours)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12.5))
                .foregroundStyle(Color.muted)
                .lineLimit(1)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, isCentred ? 0 : max(8, min(10, height - 24)))
            }
        }
        .overlay(alignment: .leading) { color.frame(width: 4) }
        .clipShape(.rect(cornerRadius: min(8, height / 2)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(
            AttributedString(localized: "**\(name) out of office** \(hours)").characters,
        )))
    }
}

extension TimeOffBand where Action == EmptyView {
    /// A band with no button, as History marks a day.
    init(color: Color, text: AttributedString) {
        self.init(color: color, text: text) { EmptyView() }
    }
}

#Preview("Time off") {
    let name = "Globex"
    VStack(alignment: .leading, spacing: 12) {
        StartRow(key: "2", hatching: .indigo) {
            WorkspaceDot(color: .indigo, isOutlined: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name)
                    .fontWeight(.semibold)
                Text(outOfOfficeText(.allDay))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
        }
        let text = AttributedString(localized: "**\(name) is out of office** all day")
        TimeOffBand(color: WorkspaceColor.indigo.color, text: text) {
            Button("Work anyway") {}
                .buttonStyle(PanelButtonStyle(isOnSurface: true))
        }
    }
    .padding(20)
    .frame(width: 520)
    .panelSurface()
}
