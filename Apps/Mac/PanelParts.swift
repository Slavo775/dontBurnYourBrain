import DontBurnCore
import SwiftUI

extension View {
    /// The panel's text, and its background with its corners and hairline.
    /// The corners are 16 pt, as the panels', or 18 pt for the session
    /// switcher's strip, the prototype's `m-hud`.
    func panelSurface(cornerRadius: CGFloat = 16) -> some View {
        font(.system(size: 13))
            .foregroundStyle(Color.ink)
            .background(Color.surface, in: .rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color.ring)
            }
    }
}

/// A panel title on the left, an optional line under it, and an optional
/// control on the right, centred beside both, as the prototype's `m-head`.
struct PanelTitle<Subtitle: View, Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let subtitle: Subtitle
    @ViewBuilder let trailing: Trailing

    init(_ title: LocalizedStringKey, @ViewBuilder subtitle: () -> Subtitle, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle()
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                subtitle
            }
            Spacer()
            trailing
        }
        .frame(minHeight: 36)
    }
}

extension PanelTitle where Subtitle == EmptyView {
    /// A title with no line under it.
    init(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, subtitle: { EmptyView() }, trailing: trailing)
    }
}

/// Widens the panel, or collapses the wide one. ⌘E does the same.
struct ExpandButton: View {
    let navigation: PanelNavigation

    var body: some View {
        Button {
            navigation.isExpanded.toggle()
        } label: {
            Image(systemName: navigation.isExpanded
                ? "arrow.up.right.and.arrow.down.left"
                : "arrow.down.left.and.arrow.up.right")
        }
        .buttonStyle(PanelIconButtonStyle())
        .accessibilityLabel(navigation.isExpanded ? "Collapse the panel" : "Expand the panel")
    }
}

/// The prototype's `m-icon`, with its hover look while pressed, as the four
/// quick actions have theirs.
private struct PanelIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(configuration.isPressed ? Color.ink : Color.muted)
            .frame(width: 30, height: 30)
            .background(configuration.isPressed ? Color.sunken : Color.clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect(cornerRadius: 8))
    }
}

struct PanelBackButton: View {
    let action: () -> Void

    var body: some View {
        Button("Back", action: action)
            .buttonStyle(PanelButtonStyle())
    }
}

/// The prototype's small button (`m-btn`), or its dark one (`m-btn go`).
struct PanelButtonStyle: ButtonStyle {
    /// The dark one, ink on the surface, such as Focus.
    var isProminent = false
    /// The prototype's `big` one, a window's main action, such as Time review's Send.
    var isLarge = false
    /// The surface with a hairline, for a button on a tinted or hatched band,
    /// such as Today's "Work anyway".
    var isOnSurface = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let corner: CGFloat = isLarge ? 10 : 8
        configuration.label
            .font(.system(size: isLarge ? 14 : 13, weight: .medium))
            .foregroundStyle(isProminent ? Color.surface : Color.ink)
            .padding(.horizontal, isLarge ? 18 : 12)
            .padding(.vertical, isLarge ? 12 : 8)
            .background(background(isPressed: configuration.isPressed), in: .rect(cornerRadius: corner))
            .overlay {
                if isOnSurface {
                    RoundedRectangle(cornerRadius: corner).strokeBorder(Color.line)
                }
            }
            .contentShape(.rect(cornerRadius: corner))
            .opacity(isEnabled ? 1 : 0.45)
    }

    private func background(isPressed: Bool) -> Color {
        if isProminent {
            return Color.ink.opacity(isPressed ? 0.8 : 1)
        }
        if isOnSurface {
            return isPressed ? Color.sunken : Color.surface
        }
        return isPressed ? Color.line : Color.sunken
    }
}

/// A workspace's dot, or its outline for a workspace that is off, as the
/// prototype's `m-start.away` draws it.
struct WorkspaceDot: View {
    let color: WorkspaceColor
    var isOutlined = false

    var body: some View {
        Circle()
            .fill(isOutlined ? Color.clear : color.color)
            .strokeBorder(isOutlined ? color.color : Color.clear, lineWidth: 1.5)
            .frame(width: 10, height: 10)
    }
}

/// The amber strip under the actions while agent sessions wait, the
/// prototype's `m-alert`. For one session: its project or folder, its profile
/// and terminal, and Focus where its row has it. For several: how many, and
/// a click opens the expanded panel, where they are listed. It takes no keys.
struct NeedsYouStrip: View {
    let needsYou: NeedsYou
    let navigation: PanelNavigation

    var body: some View {
        if needsYou.rows.count == 1, let row = needsYou.rows.first {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(row.name) needs you")
                        .fontWeight(.semibold)
                    Text(verbatim: row.source)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if row.canFocus {
                    Button(.focusSession) { needsYou.focus(row.id) }
                        .buttonStyle(PanelButtonStyle(isProminent: true))
                        .fixedSize()
                        .disabled(needsYou.isFocusing)
                        // The strip's action, below, so it stays one element, as a session row does.
                        .accessibilityHidden(true)
                }
            }
            .modifier(StripSurface())
            .accessibilityElement(children: .combine)
            .accessibilityActions {
                // Only while the button works, as on a session row.
                if row.canFocus, !needsYou.isFocusing {
                    Button(.focusSession) { needsYou.focus(row.id) }
                }
            }
        } else if needsYou.rows.count > 1 {
            Button {
                navigation.isExpanded = true
            } label: {
                HStack(spacing: 12) {
                    Text("\(needsYou.rows.count) sessions need you")
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.muted)
                        .accessibilityHidden(true)
                }
                .modifier(StripSurface())
                .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }
}

/// The strip's amber background, padding and corners.
private struct StripSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.warnSoft, in: .rect(cornerRadius: 12))
    }
}

/// A borderless panel that can become key and hands key presses to `onKey` first.
final class KeyPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?

    /// A panel that floats over every app, in every Space and over full
    /// screen, with its own background, and never makes the app active.
    static func floating() -> KeyPanel {
        let panel = KeyPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true,
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        // The app is never active, so a panel that hides on deactivation would never show.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        return panel
    }

    override var canBecomeKey: Bool {
        true
    }

    /// Whether an input method composes text in the focused field, as for an
    /// accent or a word in Japanese: its field editor shows that text marked.
    var isComposing: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true {
            return
        }
        super.sendEvent(event)
    }
}

extension View {
    /// The surface of a ``StartRow``, for a tile that sits two by two too:
    /// sunken, or outlined for a ghost, with an ink outline for the default,
    /// or hatched in a colour.
    func startRowSurface(isGhost: Bool = false, isDefault: Bool = false, hatching: WorkspaceColor? = nil) -> some View {
        background(isGhost || hatching != nil ? Color.clear : Color.sunken, in: .rect(cornerRadius: 12))
            .background {
                if let hatching {
                    Hatching(color: hatching.color).clipShape(.rect(cornerRadius: 12))
                }
            }
            .overlay {
                if isDefault {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.ink, lineWidth: 2)
                } else if isGhost {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line)
                }
            }
            .contentShape(.rect(cornerRadius: 12))
    }
}

/// A workspace as a tile, while the workspaces sit two by two in the
/// expanded panel, after the prototype's `m-quick two`: its dot, its name and
/// its key on the first line, and under the name its length, or the words of
/// its time off, which may take two lines. As tall as its row, so the
/// panel's fit counts true. A longer name is cut with "…".
struct WorkspaceTile: View {
    let workspace: Workspace
    let key: String?
    let off: WorkspaceOff?
    /// Hatched, with an outlined dot and no length, while a start asks first.
    let isOff: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                WorkspaceDot(color: workspace.color, isOutlined: isOff)
                // Up to the key, with no room taken by a spacer, so "Personal" reads whole.
                Text(workspace.name.shownName)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let key {
                    KeyCap(key)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                if !isOff {
                    Text(blockLength(workspace.defaultBlockMinutes))
                        .font(.system(size: 12))
                }
                if let off {
                    Text(outOfOfficeText(off))
                        .font(.system(size: 11))
                        .lineLimit(isOff ? 2 : 1)
                }
            }
            .foregroundStyle(Color.muted)
            // Under the name, past the dot and the room after it.
            .padding(.leading, 18)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: WorkspaceList.rowHeight, alignment: .leading)
        .startRowSurface(hatching: isOff ? workspace.color : nil)
    }
}
