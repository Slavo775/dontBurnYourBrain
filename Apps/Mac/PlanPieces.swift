import SwiftUI

// What a day's plan looks like, the same on today and on a past day.

extension View {
    /// The numbers of a day's plan beside its timeline: the prototype's 236 pt,
    /// clear of the timeline's scroll bar and level with its first hour. While
    /// the day is narrow, below the timeline, under a hairline, full width.
    func planRailPlacement(isNarrow: Bool) -> some View {
        padding(isNarrow ? EdgeInsets(top: 14, leading: 20, bottom: 16, trailing: 28)
            : EdgeInsets(top: 10, leading: 16, bottom: 20, trailing: 28))
            .frame(width: isNarrow ? nil : PlanSummaryRail.width + 16 + 28, alignment: .topLeading)
            .frame(maxWidth: isNarrow ? .infinity : nil, alignment: .leading)
            .overlay(alignment: .top) {
                if isNarrow {
                    Color.line.frame(height: 1)
                }
            }
    }

    /// The words of an item `height` tall that lies behind the others on a
    /// day, in the strip they leave at its right, with `stripsAfter` strips
    /// right of its own. Under 40 pt they stand in its middle.
    func pastStripWords(height: CGFloat, stripsAfter: Int) -> some View {
        font(.system(size: height < 14 ? 9 : 11))
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.top, height < 40 ? 0 : 6)
            .frame(width: TodayTimeline.pastStrip, alignment: .leading)
            .padding(.trailing, CGFloat(stripsAfter) * TodayTimeline.pastStrip)
    }

    /// The labels over the columns of a page's rows: Time review's,
    /// Proposed's and the tasks'. On two lines rather than cut. VoiceOver
    /// skips them, since each row names what its numbers are.
    nonisolated func columnHeadStyle() -> some View {
        lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.muted)
            .padding(.bottom, 6)
            .frame(minHeight: 30, alignment: .bottom)
            .accessibilityHidden(true)
    }
}

/// "done" and "plan" over the numbers of a plan, see ``PlanTimeRow``, whose label names them for VoiceOver.
struct PlanTableHead: View {
    var body: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            Text("done")
                .frame(width: PlanSummaryRail.column, alignment: .trailing)
            Text("plan")
                .frame(width: PlanSummaryRail.column, alignment: .trailing)
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.muted)
        .frame(minHeight: 22)
        .accessibilityHidden(true)
    }
}
