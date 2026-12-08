import Charts
import DontBurnCore
import SwiftUI

/// One bar per day or week, stacked by workspace in the workspace colors,
/// with its total above it, as the prototype draws History. A click on a bar,
/// or VoiceOver's press, opens it. Under the label of a day or week with
/// time off, a hatched mark per workspace says so, such as "Globex off".
struct RangeChart: View {
    let totals: RangeTotals
    let now: Date
    let timeOff: [DayTimeOff]
    let open: (RangeTotals.Bar) -> Void

    /// The bar's share of its column, about the prototype's 52 pt in a week.
    private static let width = MarkDimension.ratio(0.55)
    /// The height of a mark, and the room between two.
    private static let markHeight: CGFloat = 18, markGap: CGFloat = 4

    var body: some View {
        let most = totals.bars.map { marks(of: $0).count }.max() ?? 0
        chart
            .frame(height: 250)
            // The marks hang below the labels, in this room.
            .padding(.bottom, most == 0 ? 0 : 6 + CGFloat(most) * (Self.markHeight + Self.markGap))
    }

    /// The time off of the bar's days, in day order.
    private func timeOff(of bar: RangeTotals.Bar) -> [DayTimeOff] {
        let days = Set(bar.days.map(\.day))
        return timeOff.filter { days.contains($0.day) }
    }

    /// The time off of the bar's days, one note per workspace, in order.
    private func marks(of bar: RangeTotals.Bar) -> [DayTimeOff.Note] {
        var seen = Set<UUID?>()
        return timeOff(of: bar).flatMap(\.notes).filter { seen.insert($0.id).inserted }
    }

    /// What VoiceOver reads of the bar's time off: a sentence per workspace and
    /// day, each workspace's days together in the order of its marks. A bar of
    /// several days names each day, so each keeps its own note, such as
    /// "Monday 7 December: Globex out of office all day, worked anyway."
    private func spokenTimeOff(of bar: RangeTotals.Bar) -> [String] {
        let days = timeOff(of: bar)
        return marks(of: bar).flatMap { mark in
            days.compactMap { day in
                day.notes.first { $0.id == mark.id }.map { note in
                    guard bar.days.count > 1 else { return String(localized: "\(note.spoken).") }
                    let name = day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                    return String(localized: "\(name): \(note.spoken).")
                }
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(totals.bars) { bar in
                let name = label(bar)
                let shown = bar.totals.filter { $0.time.tracked > 0 }
                ForEach(shown) { total in
                    let corner: CGFloat = total.id == shown.last?.id ? 6 : 0
                    BarMark(x: .value("Day", name), y: .value("Hours", total.time.tracked / 3600), width: Self.width)
                        .foregroundStyle(total.workspace.color.color)
                        // A 2 pt gap above each part but the top one, whose corners are rounded.
                        .offset(yEnd: corner > 0 ? 0 : 2)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner))
                        .accessibilityHidden(true)
                }
            }
        }
        // Every day or week, empty ones included, so a quiet day never hides.
        .chartXScale(domain: totals.bars.map(label))
        .chartYScale(domain: 0 ... top)
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let name = value.as(String.self) {
                        Text(verbatim: name)
                    }
                }
                .font(.callout)
                .foregroundStyle(Color.muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, top / 2, top]) { value in
                let hours = value.as(Double.self) ?? 0
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: hours == 0 ? [] : [3, 3]))
                    .foregroundStyle(Color.line)
                AxisValueLabel {
                    if hours == 0 {
                        Text(verbatim: "0")
                    } else {
                        Text("\(Int(hours)) h")
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.muted)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    let plot = geometry[frame]
                    let column = plot.width / CGFloat(max(totals.bars.count, 1))
                    ForEach(totals.bars) { bar in
                        let height = bar.total.tracked / 3600
                        if let center = proxy.position(forX: label(bar)), let barTop = proxy.position(forY: height) {
                            // The total 6 pt above the bar. The bar's button reads it to VoiceOver.
                            Text(verbatim: MenuBarLabel.hoursAndMinutes(bar.total.tracked))
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .foregroundStyle(bar.total.tracked > 0 ? Color.ink : Color.muted)
                                .fixedSize()
                                .position(x: plot.minX + center, y: plot.minY + barTop - 14)
                                .accessibilityHidden(true)
                            let marks = marks(of: bar)
                            BarButton(
                                bar: bar, span: totals.range.span, name: spokenName(bar),
                                timeOff: spokenTimeOff(of: bar),
                            ) {
                                open(bar)
                            }
                            // A day or week still to come has nothing to open.
                            .disabled(bar.start > now)
                            .frame(width: column, height: plot.height)
                            .position(x: plot.minX + center, y: plot.midY)
                            if !marks.isEmpty {
                                let height = CGFloat(marks.count) * (Self.markHeight + Self.markGap) - Self.markGap
                                VStack(spacing: Self.markGap) {
                                    ForEach(marks) { TimeOffTag(note: $0, height: Self.markHeight) }
                                }
                                .frame(maxWidth: column - 8)
                                .position(x: plot.minX + center, y: geometry.size.height + 6 + height / 2)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The top of the hours axis: the first round number at or above the
    /// tallest bar, so the axis reads 0, half of it and all of it.
    private var top: Double {
        let tallest = (totals.bars.map(\.total.tracked).max() ?? 0) / 3600
        return [2, 4, 6, 8, 10, 12, 16, 20, 24, 30, 40, 50, 60, 80, 100, 120, 160, 200].first { $0 >= tallest } ?? 200
    }

    /// `Mon 12` for a day, `12–18` for the days of a week.
    private func label(_ bar: RangeTotals.Bar) -> String {
        guard totals.range.span == .month else {
            return bar.start.formatted(.dateTime.weekday(.abbreviated).day())
        }
        let last = bar.days.last?.day ?? bar.start
        return last == bar.start
            ? bar.start.formatted(.dateTime.day())
            : (bar.start ..< last).formatted(.interval.day())
    }

    /// The bar's days in full, for VoiceOver.
    private func spokenName(_ bar: RangeTotals.Bar) -> String {
        let last = bar.days.last?.day ?? bar.start
        return last == bar.start
            ? bar.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : (bar.start ..< last).formatted(.interval.day().month(.wide))
    }
}

/// One workspace's time off under a bar, as a small Today band: hatched in
/// its colour with a 3 pt bar of it, and "Globex off". The bar's button
/// reads the whole sentence to VoiceOver.
private struct TimeOffTag: View {
    let note: DayTimeOff.Note
    let height: CGFloat

    var body: some View {
        Text(note.mark)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .frame(height: height)
            .background { Hatching(color: note.color) }
            .overlay(alignment: .leading) { note.color.frame(width: 3) }
            .clipShape(.rect(cornerRadius: 5))
            .help(note.spoken)
            .accessibilityHidden(true)
    }
}

/// The clear button over one bar's column. A click opens the bar, and
/// VoiceOver reads the bar as one element with its time per workspace, then
/// its time off.
private struct BarButton: View {
    let bar: RangeTotals.Bar
    let span: HistoryRange.Span
    /// The bar's days in full.
    let name: String
    /// Its time off, a sentence each.
    let timeOff: [String]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(span == .week ? Text("Open this day") : Text("Open this week"))
        .accessibilityLabel(label)
    }

    /// `Monday 12 January. Acme, 3 hours. Globex, 2 hours, 30 minutes. In all, 5 hours, 30 minutes.`
    /// One sentence per workspace, because a spoken time holds commas itself.
    /// Then its time off, such as `Globex out of office all day.`
    private var label: Text {
        let parts = bar.totals.filter { $0.time.tracked > 0 }
            .map { String(localized: "\($0.workspace.name.shownName), \(spokenTime($0.time.tracked)).") }
        let tracked = parts.isEmpty
            ? Text("\(name). Nothing tracked.")
            : Text("\(name). \(parts.joined(separator: " ")) In all, \(spokenTime(bar.total.tracked)).")
        guard !timeOff.isEmpty else { return tracked }
        return Text("\(tracked) \(timeOff.joined(separator: " "))")
    }
}
