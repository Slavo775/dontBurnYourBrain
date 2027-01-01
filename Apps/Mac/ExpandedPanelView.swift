import DontBurnCore
import SwiftUI

/// The panel: compact, or wide with the sessions beside the block.
struct PanelView: View {
    let countdown: Countdown
    let sessions: SessionColumn
    let needsYou: NeedsYou
    let navigation: PanelNavigation
    let settings: SettingsNavigation
    /// Today's meetings, or `nil` for none.
    var calendars: CalendarConnection?
    /// The trackers its meetings ask whether time goes by itself, or `nil` for none.
    var trackers: TrackerConnections?
    /// The owner's other tools, which the sessions' rows open, or `nil` for none.
    var tools: OtherTools?
    let openWindow: () -> Void
    /// Opens the window on Today, as "Today"'s "+N more" row does.
    var openToday: () -> Void = {}

    var body: some View {
        Group {
            if navigation.isExpanded {
                ExpandedPanelView(
                    countdown: countdown, sessions: sessions, navigation: navigation, settings: settings,
                    openWindow: openWindow, openToday: openToday,
                )
            } else {
                CompactPanelView(countdown: countdown, navigation: navigation, needsYou: needsYou)
            }
        }
        .environment(calendars)
        .environment(\.trackers, trackers)
        .environment(tools)
    }
}

/// The wide panel: the timer on the left, the sessions on the right, and
/// today's totals below them. At most as tall as its cap: "Today" scrolls
/// with the page's middle, and the footer stays at the bottom.
struct ExpandedPanelView: View {
    let countdown: Countdown
    let sessions: SessionColumn
    let navigation: PanelNavigation
    let settings: SettingsNavigation
    let openWindow: () -> Void
    var openToday: () -> Void = {}

    /// The footer's height as drawn, which the timer's column leaves it under the cap.
    @State private var footerHeight: CGFloat = 0

    private static let timerWidth: CGFloat = 320
    private static let width = timerWidth + SessionColumnView.width

    var body: some View {
        VStack(spacing: 0) {
            // The timer alone sets the height, at least 500 pt while the cap
            // leaves room, so the panel never jumps as sessions come and go. A longer list scrolls.
            ColumnHeight(minimum: 500, maximum: navigation.heightCap - footerHeight) {
                FittedColumn(
                    room: navigation.heightCap - footerHeight - 44, scrolls: navigation.page != .issue,
                    isExpanded: true, shownRow: navigation.shownRow(countdown), gutter: 22,
                ) {
                    TimerPart(countdown: countdown, navigation: navigation, sessions: sessions, section: .top)
                } middle: {
                    TimerPart(countdown: countdown, navigation: navigation, sessions: sessions, section: .middle)
                    // On the main page only, so the other pages keep their height.
                    if navigation.page == .main {
                        PanelTodayList(
                            countdown: countdown, navigation: navigation, sessions: sessions, openToday: openToday,
                        )
                    }
                } bottom: {
                    TimerPart(countdown: countdown, navigation: navigation, sessions: sessions, section: .bottom)
                }
                // Each column is read as a whole, not line by line across both.
                .accessibilityElement(children: .contain)
                .padding(22)
                .frame(width: Self.timerWidth, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                SessionColumnView(sessions: sessions, settings: settings)
                    .accessibilityElement(children: .contain)
                    .overlay(alignment: .leading) {
                        Color.line.frame(width: 1)
                    }
            }
            ExpandedFooter(totals: countdown.totals, openWindow: openWindow)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        // Around the footer too: without a width of its own its text wraps at
        // the window's smallest size, and the window grows taller than the panel.
        .frame(width: Self.width)
        .panelSurface()
        .panelHeight(atMost: navigation.heightCap)
    }
}

/// Today's totals per workspace, and the way to the window.
private struct ExpandedFooter: View {
    let totals: [DayLog.Total]
    let openWindow: () -> Void

    var body: some View {
        HStack(spacing: 22) {
            // More workspaces than fit scroll sideways.
            ScrollView(.horizontal) {
                HStack(spacing: 22) {
                    ForEach(totals) { total in
                        HStack(spacing: 6) {
                            WorkspaceName(workspace: total.workspace)
                            Text(MenuBarLabel.hoursAndMinutes(total.tracked))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .scrollIndicators(.never)
            Button(action: openWindow) {
                Text("Open window ⌘O")
                    .fontWeight(.medium)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.surface, in: .rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Color.line)
                    }
                    .contentShape(.rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open the window")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.sunken, in: .rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
        .overlay(alignment: .top) {
            Color.line.frame(height: 1)
        }
    }
}

#if DEBUG
@MainActor
private func expandedPanel(_ scenario: TimerScenario, _ sessions: SessionScenario) -> some View {
    let navigation = PanelNavigation()
    navigation.isExpanded = true
    let countdown = Countdown.preview(scenario)
    countdown.isPanelOpen = true
    let column = SessionColumn.preview(sessions)
    return PanelView(
        countdown: countdown, sessions: column, needsYou: NeedsYou(column: column, alerts: nil), navigation: navigation,
        settings: SettingsNavigation(), openWindow: {},
    )
}

#Preview("Running") {
    expandedPanel(.running, .list)
}

#Preview("Nothing running") {
    expandedPanel(.idle, .list)
}

#Preview("Many sessions") {
    expandedPanel(.paused, .many)
}

#Preview("No sessions") {
    expandedPanel(.running, .empty)
}

#Preview("No hook") {
    expandedPanel(.idle, .noHook)
}
#endif
