import DontBurnCore
import SwiftUI

/// What goes to the tracker, typed as `h:mm` between − and +, kept on
/// Return, when it loses the focus and when it goes away, as
/// ``DontBurnCore/TimeReview/change(typed:over:)`` says. Anything else goes
/// back to the number before.
struct HoursField: View {
    let key: String
    let time: TimeInterval
    let keep: (TimeInterval) -> Void

    /// What is typed, or `nil` while it shows `time`.
    @State private var typed: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            "Goes to the tracker",
            // The field writes its text back as the focus comes and goes, with no key pressed,
            // so only a text other than the shown one counts as typed.
            text: Binding(get: { shown }, set: { text in
                if text != shown {
                    typed = text
                }
            }),
        )
        .labelsHidden()
        .textFieldStyle(.plain)
        .multilineTextAlignment(.center)
        .font(.system(size: 14, weight: .semibold).monospacedDigit())
        .frame(width: 46, height: 32)
        .accessibilityLabel(Text("Hours for \(key)"))
        .focused($isFocused)
        .onSubmit(commit)
        .onChange(of: isFocused) {
            if !isFocused {
                commit()
            }
        }
        // "Back to <day>", ⌘[ and another day take the review away without taking the focus first,
        // so typed hours would be lost. Keeping never sends.
        .onDisappear(perform: commit)
    }

    /// What the field shows: the typed text, or `time`.
    private var shown: String {
        typed ?? MenuBarLabel.hoursAndMinutes(time)
    }

    /// Keeps the typed time when it changes the shown one. Every way the
    /// field commits comes here, so nothing typed keeps nothing.
    private func commit() {
        if let typed, let time = TimeReview.change(typed: typed, over: time) {
            keep(time)
        }
        typed = nil
    }
}

#if DEBUG
#Preview {
    HoursField(key: "ACM-412", time: 90 * 60) { _ in }
        .padding()
}
#endif
