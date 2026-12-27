import AppKit
import DontBurnCore
import SwiftUI

/// "Break for": an optional note, then one row per break length on the keys
/// 1 to 4, with Back. The last length used is preselected, and Return starts
/// it; the panel's keys handle both. The title and the note are the top, and
/// the lengths the middle, see ``PanelSection``, where the preselected one is
/// kept in view, see ``PanelNavigation/shownRow(_:)``.
struct BreakLengthList: View {
    let countdown: Countdown
    @Bindable var navigation: PanelNavigation
    /// The last few break notes, newest first, offered as quick picks. With
    /// none, their row is left out.
    var picks: [String] = []
    var section = PanelSection.top

    var body: some View {
        switch section {
        case .top:
            PanelTitle("Break for") {
                PanelBackButton { navigation.page = .main }
            }
            BreakNoteField(note: $navigation.breakNote, picks: picks)
        case .middle:
            lengths
        case .bottom:
            EmptyView()
        }
    }

    private var lengths: some View {
        VStack(spacing: 8) {
            ForEach(Array(TimerEngine.breakLengthChoices.enumerated()), id: \.element) { position, minutes in
                let isPreselected = minutes == countdown.breakMinutes
                Button {
                    navigation.startBreak(minutes: minutes, with: countdown)
                } label: {
                    StartRow(key: "\(position + 1)", isDefault: isPreselected) {
                        Text("\(minutes) min")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(minutes) minutes")
                .accessibilityAddTraits(isPreselected ? .isSelected : [])
                .id(AnyHashable(minutes))
            }
        }
    }
}

extension BreakLengthKey {
    /// The key `event` presses on "Break for": Return or the keypad's
    /// Enter, Escape, a number key, or another.
    init(_ event: NSEvent) {
        self = switch event.keyCode {
        case 36, 76: .return
        case 53: .escape
        default: event.characters.flatMap { Int($0) }.map(BreakLengthKey.digit) ?? .other
        }
    }
}

extension CustomBlockKey {
    /// The key `event` presses on the custom block form: Return or the
    /// keypad's Enter, Escape, or another.
    init(_ event: NSEvent) {
        self = switch event.keyCode {
        case 36, 76: .return
        case 53: .escape
        default: .other
        }
    }
}

/// "Break for"'s note: a field in an outlined row, quieter than the lengths
/// below it, and under it up to three of the last break notes as quick
/// picks, each cut to share the row. A pick fills the field, and a click on
/// the one chosen empties it. Nothing gives the field the focus, so the
/// lengths' keys work as soon as the page opens. A click in it does.
private struct BreakNoteField: View {
    @Binding var note: String
    let picks: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StartRow(key: nil, isGhost: true) {
                Text("Note")
                    .foregroundStyle(Color.muted)
                NoteField(note: $note)
            }
            if !picks.isEmpty {
                HStack(spacing: 6) {
                    ForEach(picks.prefix(3), id: \.self, content: pick)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Recent notes")
            }
        }
    }

    /// One quick pick: a capsule with the note, outlined in ink once chosen, so it stands out by shape too.
    private func pick(_ text: String) -> some View {
        let isChosen = note == text
        return Button {
            note = isChosen ? "" : text
        } label: {
            Text(verbatim: text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isChosen ? Color.ink : Color.muted)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .overlay {
                    Capsule().strokeBorder(isChosen ? Color.ink : Color.line, lineWidth: isChosen ? 1.5 : 1)
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A note typed in a panel row, at its right as the rows' other values,
/// with the entry sheet's prompt, so it shows while empty.
struct NoteField: View {
    @Binding var note: String

    var body: some View {
        TextField("Note", text: $note, prompt: Text("Add a note"))
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
    }
}

#if DEBUG
#Preview("Break for, with quick picks") {
    let navigation = PanelNavigation()
    navigation.breakNote = "Lunch"
    return VStack(alignment: .leading, spacing: 20) {
        BreakLengthList(countdown: .preview(.running), navigation: navigation, picks: ["Lunch", "Walk", "Coffee"])
        BreakLengthList(countdown: .preview(.running), navigation: navigation, section: .middle)
    }
    .padding(20)
    .frame(width: 328)
    .panelSurface()
}
#endif
