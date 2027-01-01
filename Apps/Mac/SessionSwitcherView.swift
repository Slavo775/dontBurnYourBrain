import DontBurnCore
import SwiftUI

/// The session switcher's strip, the prototype's `m-hud`: one tile per
/// session with its project and state, the selected one marked, and a line
/// that names it, "needs you" for a waiting one. With no session, one line
/// says so. Too many tiles for the screen scroll, keeping the selected one in view.
///
/// VoiceOver reads the strip as a whole, each tile with its state, and the
/// selected tile as selected.
struct SessionSwitcherView: View {
    let strip: SwitcherStrip

    private static let tileWidth: CGFloat = 92
    private static let spacing: CGFloat = 8
    private static let padding: CGFloat = 16

    var body: some View {
        let switcher = strip.switcher
        let innerWidth = strip.maxWidth - 2 * Self.padding
        VStack(spacing: 12) {
            if switcher.rows.isEmpty {
                Text("No sessions on this Mac.")
                    .foregroundStyle(Color.muted)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: Self.spacing) {
                            let showsKeys = switcher.rows.contains { $0.issue != nil }
                            ForEach(switcher.rows) { row in
                                SwitcherTile(
                                    row: row, isSelected: row.id == switcher.selected?.id, showsKey: showsKeys,
                                )
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .frame(width: min(tilesWidth(switcher.rows.count), innerWidth))
                    // As tall as the tiles, so the panel's fitting size holds them.
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: switcher, initial: true) {
                        if let id = switcher.selected?.id {
                            proxy.scrollTo(id)
                        }
                    }
                }
                if let selected = switcher.selected {
                    caption(selected)
                        .foregroundStyle(Color.muted)
                        .lineLimit(1)
                        .frame(maxWidth: innerWidth)
                }
            }
        }
        .padding(Self.padding)
        .panelSurface(cornerRadius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Session switcher")
    }

    private func tilesWidth(_ count: Int) -> CGFloat {
        CGFloat(count) * (Self.tileWidth + Self.spacing) - Self.spacing
    }

    private func caption(_ row: SessionList.Row) -> Text {
        let name = Text(verbatim: row.name).fontWeight(.semibold).foregroundStyle(Color.ink)
        return row.group == .needsYou ? Text("\(name) needs you, \(row.source)") : Text("\(name), \(row.source)")
    }
}

/// One session in the strip: its tile with the state's dot, its project or
/// folder under it, and its issue's key under that. A session without Focus,
/// which stepping passes over, is dimmed as the prototype's `m-row.dim` is,
/// so the skip is expected.
private struct SwitcherTile: View {
    let row: SessionList.Row
    let isSelected: Bool
    /// Whether the tile has the key's line, empty without an issue, so all
    /// tiles stay as tall when any session has an issue.
    let showsKey: Bool

    var body: some View {
        VStack(spacing: 8) {
            SessionTile(
                color: row.color, group: row.group, size: 46, dimsIdle: false,
                neutral: isSelected ? Color.surface : Color.sunken,
            )
            VStack(spacing: 2) {
                Text(verbatim: row.name)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                if showsKey {
                    // A space keeps the line's height on a tile without an issue.
                    Text(verbatim: row.issue?.key ?? " ")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.muted)
                }
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 4)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(width: 92)
        .background(isSelected ? Color.sunken : Color.clear, in: .rect(cornerRadius: 12))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12).strokeBorder(row.color?.color ?? Color.ink, lineWidth: 2)
            }
        }
        .opacity(row.canFocus ? 1 : 0.55)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.issue.map { Text("\(row.name), \($0.key)") } ?? Text(verbatim: row.name))
        .accessibilityValue(Text(row.group.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension SessionList.Row {
    /// The line that names the selected session in the switcher, such as
    /// "acme-web needs you, Claude (acme) in iTerm2", for VoiceOver.
    var switcherCaption: String {
        group == .needsYou
            ? String(localized: "\(name) needs you, \(source)")
            : String(localized: "\(name), \(source)")
    }
}

#if DEBUG
@MainActor
private func switcherStrip(_ scenario: SessionScenario, steps: Int = 0) -> some View {
    let strip = SwitcherStrip()
    strip.switcher = SessionSwitcher(list: SessionColumn.preview(scenario).listUnderAll())
    for _ in 0 ..< steps {
        strip.switcher.step(.forward)
    }
    return SessionSwitcherView(strip: strip)
        .padding()
}

#Preview("Sessions") {
    switcherStrip(.list)
}

#Preview("Stepped") {
    switcherStrip(.list, steps: 2)
}

#Preview("Many sessions") {
    switcherStrip(.many, steps: 7)
}

#Preview("No sessions") {
    switcherStrip(.empty)
}
#endif
