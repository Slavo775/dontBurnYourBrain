import AppKit
import DontBurnCore
import SwiftData
import SwiftUI

/// The window with Today and History, opened with ⌘O from the panel and from
/// the right-click menu.
///
/// An `NSWindow` held here rather than a SwiftUI scene, so the panel's key
/// handler, which has no SwiftUI environment, can open it too. The app has no
/// Dock icon, so the window opens behind the active app unless the app is
/// activated and the window ordered front by hand.
@MainActor
final class MainWindowController {
    private let container: ModelContainer?
    private let fixedTime: Date?
    private let trackers: TrackerConnections?
    private let countdown: Countdown

    private lazy var window: NSWindow = {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: true,
        )
        window.title = Bundle.main.displayName
        window.isReleasedWhenClosed = false
        // The title bar shows the surface beneath it, as in the prototype.
        window.titlebarAppearsTransparent = true
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.contentViewController = NSHostingController(
            rootView: MainWindowView(
                container: container, fixedTime: fixedTime, onChange: { [countdown] in countdown.reschedule() },
                trackers: trackers, calendars: countdown.calendars, countdown: countdown,
            ),
        )
        window.setContentSize(NSSize(width: 860, height: 560))
        window.contentMinSize = NSSize(width: 680, height: 400)
        window.center()
        window.setFrameAutosaveName("MainWindow")
        return window
    }()

    /// A window over the store in `container`, or saying the data could not be
    /// opened when it is `nil`. Every saved change refreshes `countdown`, so
    /// the menu bar item and the panel follow at once. An entry's issue picker
    /// reaches its project's tracker through `trackers`. Today shows the
    /// meetings of the countdown's calendars, and marks time off worked anyway through it.
    init(container: ModelContainer?, fixedTime: Date?, trackers: TrackerConnections?, countdown: Countdown) {
        self.container = container
        self.fixedTime = fixedTime
        self.trackers = trackers
        self.countdown = countdown
    }

    /// Opens the window, or brings it forward, in front of the active app.
    func show() {
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        // `activate()` is only a request, which another active app may decline.
        window.orderFrontRegardless()
    }
}

/// The sidebar items.
private enum WindowPage: Hashable {
    case today
    case history
    case review
}

/// The sidebar with Today, History and Time review and last week's totals,
/// and the chosen page. Time review shows only while a project's tracker
/// keeps time, with the count of today's rows that wait for their tracker.
struct MainWindowView: View {
    let container: ModelContainer?
    let fixedTime: Date?
    let onChange: () -> Void
    /// The trackers an entry's issue picker reaches, or `nil` for none.
    var trackers: TrackerConnections?
    /// Today's meetings, or `nil` for none.
    var calendars: CalendarConnection?
    /// What Today's "Work anyway" marks time off through, or `nil` for none.
    var countdown: Countdown?

    @State private var page: WindowPage? = .today
    /// Whether the sidebar has the keyboard focus. The window opens with it
    /// there, so nothing on a page takes the focus by itself, such as a
    /// planned block that Delete removes: only a click or Tab moves it.
    @FocusState private var isSidebarFocused: Bool
    /// The latest save of the store, so a tracker added or removed in
    /// Settings shows or hides Time review at once.
    @State private var savedAt = Date.now

    var body: some View {
        let isReviewOffered = isReviewOffered(at: savedAt)
        NavigationSplitView {
            List(selection: $page) {
                // The prototype's icons: a clock for Today, bars for History, a check for Time review.
                Label("Today", systemImage: "clock").tag(WindowPage.today)
                Label("History", systemImage: "chart.bar").tag(WindowPage.history)
                if isReviewOffered {
                    let waiting = waitingCount(at: savedAt)
                    Label {
                        HStack(spacing: 8) {
                            Text("Time review")
                            Spacer(minLength: 0)
                            if waiting > 0 {
                                WaitingBadge(count: waiting)
                            }
                        }
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                    .tag(WindowPage.review)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let context = container?.mainContext {
                    LastWeekTotals(context: context, fixedTime: fixedTime)
                }
            }
            .navigationSplitViewColumnWidth(210)
            .scrollContentBackground(.hidden)
            .background(Color.sunken)
            .focused($isSidebarFocused)
        } detail: {
            Group {
                if let context = container?.mainContext {
                    switch page {
                    case .history:
                        HistoryView(context: context, fixedTime: fixedTime, onChange: onChange) {
                            page = .today
                        }
                    case .review where isReviewOffered:
                        TimeReviewView(context: context, fixedTime: fixedTime, onChange: onChange)
                    default:
                        DayView(context: context, fixedTime: fixedTime, historyDay: nil, onChange: onChange)
                    }
                } else {
                    ContentUnavailableView(
                        "The data could not be opened",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Entries can't be shown or changed right now."),
                    )
                }
            }
            .foregroundStyle(Color.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.surface)
        }
        // Read when the window first appears, and when the focus moves without a click or Tab.
        .defaultFocus($isSidebarFocused, true)
        .environment(\.trackers, trackers)
        .environment(calendars)
        .environment(countdown)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            savedAt = .now
        }
    }

    /// How many of today's rows wait for their tracker, as the store stood at `savedAt`.
    private func waitingCount(at _: Date) -> Int {
        guard let context = container?.mainContext, let trackers else { return 0 }
        // A failed read shows no count, and Time review says why.
        return (try? TimeReview.waitingCount(
            in: context, now: fixedTime ?? .now, calendar: .current, keepsTime: { trackers.keepsTime($0, in: context) },
        )) ?? 0
    }

    /// Whether a project's tracker keeps time, as the store stood at `savedAt`.
    private func isReviewOffered(at _: Date) -> Bool {
        guard let context = container?.mainContext, let trackers else { return false }
        // A failed read hides the review, and Today and History say why.
        return (try? TimeReview.isOffered(in: context) { trackers.keepsTime($0, in: context) }) ?? false
    }
}

/// The prototype's amber count at the end of a sidebar item (`m-count`):
/// amber, as everywhere, for time a tracker keeps but has not received yet.
private struct WaitingBadge: View {
    let count: Int

    var body: some View {
        Text(count, format: .number)
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Color.warn)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Color.warnSoft, in: .capsule)
            .accessibilityLabel(Text("\(count) waiting"))
    }
}

/// Last week's time per workspace, at the bottom of the window's sidebar,
/// where it doubles as the legend for the charts.
struct LastWeekTotals: View {
    let context: ModelContext
    let fixedTime: Date?

    /// The latest save of the store or change of day: the moment last week
    /// is taken from. Only these change last week, so the sidebar never ticks.
    @State private var changedAt = Date.now

    var body: some View {
        // Read before `fixedTime`, so a save draws a fixed time again too.
        let latest = changedAt
        let now = fixedTime ?? latest
        // The prototype's "Last week" group: 12 pt muted title, then 26 pt rows.
        VStack(alignment: .leading, spacing: 0) {
            Text("Last week")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.muted)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            // A failed read reads as nothing tracked; History says why.
            let week = HistoryRange.lastWeek(now: now, calendar: .current)
            let totals = try? RangeTotals(week, in: context, now: now, calendar: .current)
            if let totals, !totals.totals.isEmpty {
                ForEach(totals.totals) { total in
                    HStack(spacing: 8) {
                        // A long name is cut, so the time always shows.
                        WorkspaceName(workspace: total.workspace)
                        Spacer(minLength: 0)
                        Text(verbatim: MenuBarLabel.hoursAndMinutes(total.time.tracked))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .frame(height: 26)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(Text("\(total.workspace.name.shownName), \(spokenTime(total.time.tracked))"))
                }
            } else {
                Text("Nothing tracked")
                    .foregroundStyle(Color.muted)
                    .frame(height: 26)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            changedAt = .now
        }
        // The week turns only at a midnight. Foundation posts this then, and on
        // wake when the day changed during sleep, when a timer would be late.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            changedAt = .now
        }
    }
}

#Preview("Sample data") {
    MainWindowView(
        container: .sample, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), onChange: {}, trackers: .sample,
    )
    .frame(width: 860, height: 560)
}

#Preview("No store") {
    MainWindowView(container: nil, fixedTime: nil, onChange: {})
        .frame(width: 860, height: 560)
}
