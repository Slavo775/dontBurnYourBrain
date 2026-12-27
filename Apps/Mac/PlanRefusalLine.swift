import DontBurnCore
import SwiftUI

/// Why the plan refused a change, or what it changed by itself with Undo, in
/// one line on a capsule at the bottom of Today's timeline or list, or what
/// of the day could not be read, at the top of its list of entries alone. A
/// change is no error, so it has a muted calendar where a refusal has the red
/// warning, and its Undo is drawn as the panel's row draws it, in semibold
/// ink, and VoiceOver reads the line and Undo as one button, as there.
struct PlanRefusalLine: View {
    let reason: String
    /// Undoes what the line tells of, or `nil` for a refusal, which has none.
    var undo: (() -> Void)?

    var body: some View {
        if let undo {
            capsule
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(reason). Undo"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, undo)
        } else {
            capsule
        }
    }

    private var capsule: some View {
        HStack(spacing: 10) {
            Label {
                Text(verbatim: reason)
            } icon: {
                if undo == nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.bad)
                } else {
                    Image(systemName: "calendar")
                        .foregroundStyle(Color.muted)
                }
            }
            .lineLimit(1)
            // Over the narrowest timeline, a little smaller rather than cut, so a 12-hour clock's times stay whole.
            .minimumScaleFactor(undo == nil ? 1 : 0.9)
            if let undo {
                Button(action: undo) {
                    Text("Undo")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: .capsule)
        .overlay {
            Capsule().strokeBorder(Color.line)
        }
        .padding(.bottom, 10)
    }
}

extension PlanRefusalLine {
    /// The line over a day's entries alone, which says what of the day could not be read.
    init(_ unread: DayList.Unread) {
        reason = switch unread {
        case .plan: String(localized: "The plan could not be read. Only the entries are shown.")
        case .timeline: String(localized: "The timeline could not be read. Only the entries are shown.")
        }
    }
}

/// The line of Today's timeline or list: why the plan refused the latest
/// change, `refusal`, or else the time meetings took from it while that
/// line shows at `now`, with Undo, or nothing.
struct PlanLine: View {
    let refusal: String?
    let now: Date
    /// Undoes the time meetings took, and says why when it is refused.
    let undo: () -> Void

    @Environment(CalendarConnection.self) private var calendars: CalendarConnection?

    var body: some View {
        if let refusal {
            PlanRefusalLine(reason: refusal)
        } else if let adjustment = calendars?.planAdjustment, adjustment.isShown(at: now) {
            PlanRefusalLine(reason: adjustment.sentence, undo: undo)
        }
    }
}

#if DEBUG
#Preview("Plan line") {
    PlanLine(refusal: DayPlanError.insertChanged.sentence, now: Date(timeIntervalSince1970: 1_768_466_490)) {}
        .padding(20)
}

#Preview("Plan adjusted") {
    PlanRefusalLine(reason: "Plan adjusted for a meeting 14:00–14:30") {}
        .padding(20)
}

#Preview("Refusal") {
    PlanRefusalLine(reason: DayPlanError.inTheWay(.meeting(DateInterval(
        start: Date(timeIntervalSince1970: 1_768_469_400), duration: 3600,
    ))).sentence)
        .padding(20)
}
#endif
