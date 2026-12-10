import DontBurnCore
import SwiftUI

/// Why the plan refused a change, in one line on a capsule at the bottom of
/// Today's timeline or list.
struct PlanRefusalLine: View {
    let reason: String

    var body: some View {
        Label {
            Text(verbatim: reason)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.bad)
        }
        .font(.system(size: 12.5))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: .capsule)
        .overlay {
            Capsule().strokeBorder(Color.line)
        }
        .padding(.bottom, 10)
    }
}

#Preview("Refusal") {
    PlanRefusalLine(reason: DayPlanError.inTheWay(.meeting(DateInterval(
        start: Date(timeIntervalSince1970: 1_768_469_400), duration: 3600,
    ))).sentence)
        .padding(20)
}
