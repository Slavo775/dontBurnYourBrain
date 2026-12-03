import DontBurnCore
import SwiftUI

/// The terminal on the workspace's color, or on the prototype's neutral tile
/// for a session in no project, with the state's dot at its corner.
/// VoiceOver skips it, because the group's heading says the state.
struct SessionTile: View {
    /// The workspace's color, or `nil` for a session in no project.
    let color: WorkspaceColor?
    let group: SessionGroup
    /// The tile's side: 30 pt in a row, larger in the session switcher.
    var size: CGFloat = 30
    /// Whether an idle session's tile is dimmed, as a row's is. The
    /// switcher's strip draws it at full strength, as the prototype's `m-hud`
    /// does, so only a tile it cannot jump to is dimmed there.
    var dimsIdle = true
    /// The tile of a session in no project: sunken on the surface, and the
    /// surface on a sunken background, such as the strip's selected tile.
    var neutral = Color.sunken

    var body: some View {
        Image(systemName: "terminal")
            .font(.system(size: size * 7 / 15))
            .foregroundStyle(color == nil ? Color.ink : Color.surface)
            .frame(width: size, height: size)
            .background(color?.color ?? neutral, in: .rect(cornerRadius: size * 4 / 15))
            .opacity(dimsIdle && group == .idle ? 0.45 : 1)
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(dot)
                    .strokeBorder(Color.surface, lineWidth: 2)
                    .frame(width: 12, height: 12)
                    .offset(x: 4, y: -4)
            }
            .accessibilityHidden(true)
    }

    private var dot: Color {
        switch group {
        case .needsYou: .warn
        case .working: .good
        case .idle: .muted
        }
    }
}
