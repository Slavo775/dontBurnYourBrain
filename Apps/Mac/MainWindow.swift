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
    private let sessions: SessionMonitor?
    private let opening = WindowOpening()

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
                sessions: sessions, opening: opening,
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
    /// meetings of the countdown's calendars, and marks time off worked anyway
    /// through it. Proposed lists what the sessions of `agents` worked on.
    init(
        container: ModelContainer?, fixedTime: Date?, trackers: TrackerConnections?, countdown: Countdown,
        agents: SessionMonitor?,
    ) {
        self.container = container
        self.fixedTime = fixedTime
        self.trackers = trackers
        self.countdown = countdown
        sessions = agents
    }

    /// Opens the window, or brings it forward, in front of the active app,
    /// on Today, on today, when `onToday`, as the panel's "+N more" row asks.
    func show(onToday: Bool = false) {
        if onToday {
            opening.todayCount += 1
        }
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        // `activate()` is only a request, which another active app may decline.
        window.orderFrontRegardless()
    }
}

/// Asks an open window to show Today, on today, from outside its view.
@MainActor
@Observable
final class WindowOpening {
    /// How many times Today was asked for. Each change shows it.
    var todayCount = 0
}

/// The sidebar items.
private enum WindowPage: Hashable {
    case today
    case history
    case review
    case proposed
}

/// Time review as a day opened it: on that day, narrowed to one row or
/// whole, with "Back to" that day.
private struct ReviewOpening: Hashable {
    /// The day it was opened from, which "Back to" returns to.
    let day: Date
    /// The row "Log to KEY…" narrowed it to, or `nil` for the whole day.
    let row: TimeReview.RowID?
}

/// The sidebar with Today, History, Time review and Proposed and last
/// week's totals, and the chosen page. Time review shows only while a
/// project's tracker keeps time, with the count of today's rows that wait
/// for their tracker. Proposed shows only with it, while proposals are on
/// and the hook brought agent time that could still be proposed, with the
/// count of open proposals. A day's review line and its entries' "Log to
/// KEY…" open Time review on that day, whole or narrowed to one row, with
/// "Back to" the day, see ``DayReview``.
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
    /// The agents' time Proposed lists, and whether it shows, or `nil` for no Proposed.
    var sessions: SessionMonitor?
    /// What asks it to show Today from outside, or `nil` for nothing.
    var opening: WindowOpening?

    @State private var page: WindowPage? = .today
    /// The day a bar in History opened Today on, or `nil` for today. A choice
    /// in the sidebar opens Today on today again.
    @State private var openedDay: Date?
    /// How the day view opened Time review, or `nil`. A choice in the
    /// sidebar opens it on today again, with no way back.
    @State private var reviewing: ReviewOpening?
    /// The latest save of the store or change of day, so a tracker added or
    /// removed in Settings shows or hides Time review at once, and agent time
    /// that grew old hides Proposed.
    @State private var savedAt = Date.now

    var body: some View {
        let isReviewOffered = isReviewOffered(at: savedAt)
        let proposed = isReviewOffered ? proposedCount(at: savedAt) : nil
        NavigationSplitView {
            List(selection: Binding(get: { page }, set: {
                page = $0
                openedDay = nil
                reviewing = nil
            })) {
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
                                WaitingBadge(count: waiting, spoken: Text("\(waiting) waiting"))
                            }
                        }
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                    .tag(WindowPage.review)
                }
                if let proposed {
                    Label {
                        HStack(spacing: 8) {
                            Text("Proposed")
                            Spacer(minLength: 0)
                            if proposed > 0 {
                                // Neutral: a proposal is no tracked time yet, and amber means only that.
                                WaitingBadge(count: proposed, spoken: Text("\(proposed) proposed"), isUnsentTime: false)
                            }
                        }
                    } icon: {
                        Image(systemName: "sparkles")
                    }
                    .tag(WindowPage.proposed)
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
        } detail: {
            Group {
                if let context = container?.mainContext {
                    switch page {
                    case .history:
                        HistoryView(context: context, fixedTime: fixedTime) { day in
                            openedDay = day
                            page = .today
                        }
                    case .review where isReviewOffered:
                        TimeReviewView(
                            context: context, fixedTime: fixedTime, day: reviewing?.day, narrowedTo: reviewing?.row,
                            back: reviewing.map { opening in
                                (opening.day, {
                                    openedDay = opening.day
                                    reviewing = nil
                                    page = .today
                                })
                            },
                            onChange: onChange,
                        )
                        // Another opening is another page, with its own day and row.
                        .id(reviewing)
                    case .proposed where proposed != nil:
                        if let sessions {
                            ProposedView(context: context, monitor: sessions, fixedTime: fixedTime, onChange: onChange)
                        }
                    default:
                        DayView(context: context, fixedTime: fixedTime, day: openedDay, onChange: onChange) {
                            reviewing = ReviewOpening(day: $0, row: $1)
                            page = .review
                        }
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
        .environment(\.trackers, trackers)
        .environment(calendars)
        .environment(countdown)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            savedAt = .now
        }
        .onChange(of: opening?.todayCount) {
            page = .today
            openedDay = nil
            reviewing = nil
        }
        // Foundation posts this at midnight, and on wake when the day changed during sleep.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            savedAt = .now
        }
    }

    /// How many of today's rows wait for their tracker, as the store stood at `savedAt`.
    private func waitingCount(at _: Date) -> Int {
        guard let context = container?.mainContext, let trackers else { return 0 }
        // A failed read shows no count, and Time review says why.
        return (try? TimeReview.waitingCount(
            in: context, now: fixedTime ?? .now, calendar: .current, keepsTime: { trackers.keepsTime($0) },
        )) ?? 0
    }

    /// How many proposals are open, as the store stood at `savedAt` and the
    /// agents' time stands now, or `nil` when Proposed does not show.
    private func proposedCount(at _: Date) -> Int? {
        guard let context = container?.mainContext, let trackers, let sessions else { return nil }
        let proposals = sessions.proposals
        let keepsTime = { trackers.keepsTime($0) }
        let now = fixedTime ?? .now
        // A failed read hides Proposed, and Time review says why.
        guard proposals.isOn, (try? ProposedTime.isOffered(
            log: sessions.agentTime, in: context, now: now, calendar: .current, keepsTime: keepsTime,
        )) == true else { return nil }
        // A failed read shows no count, and Proposed says why.
        return (try? ProposedTime(
            log: sessions.agentTime, ownMinutes: proposals.ownMinutes, in: context, now: now,
            calendar: .current, keepsTime: keepsTime,
        ))?.proposals.count ?? 0
    }

    /// Whether a project's tracker keeps time, as the store stood at `savedAt`.
    private func isReviewOffered(at _: Date) -> Bool {
        guard let context = container?.mainContext, let trackers else { return false }
        // A failed read hides the review, and Today and History say why.
        return (try? TimeReview.isOffered(in: context) { trackers.keepsTime($0) }) ?? false
    }
}

/// The prototype's count at the end of a sidebar item (`m-count`): amber,
/// as everywhere, for time a tracker keeps but has not received yet, and
/// neutral for anything else.
private struct WaitingBadge: View {
    let count: Int
    /// What VoiceOver reads, such as "2 waiting".
    let spoken: Text
    /// Whether the count is time a tracker keeps but has not received yet.
    var isUnsentTime = true

    var body: some View {
        Text(count, format: .number)
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isUnsentTime ? Color.warn : Color.muted)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(isUnsentTime ? Color.warnSoft : Color.line, in: .capsule)
            .accessibilityLabel(spoken)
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
