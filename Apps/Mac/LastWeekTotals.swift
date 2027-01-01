import DontBurnCore
import SwiftData
import SwiftUI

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
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // In a low window the sidebar's rows scroll beneath it.
        .background(Color.sunken)
        .onTimeSave(in: context) { changedAt = .now }
        // The week turns only at a midnight. Foundation posts this then, and on
        // wake when the day changed during sleep, when a timer would be late.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            changedAt = .now
        }
    }
}
