import DontBurnCore
import SwiftUI

// How the panel fits under its cap, see ``PanelFit``: each page draws a top
// and a bottom that stay in place, and a middle that scrolls once the panel
// would still pass its cap after the steps. With room for everything the
// panel is as it was, with no scroll area to see.

/// Which part of a panel page a view draws, see ``FittedColumn``.
enum PanelSection {
    /// The top, which stays in place: the question, the title or the
    /// header, the countdown and the actions, and the plan line.
    case top
    /// The middle, which scrolls once the panel would pass its cap.
    case middle
    /// The bottom, which stays in place, such as the custom block form's Start.
    case bottom
}

@MainActor
extension PanelFit {
    #if DEBUG
    /// The screen height `-DontBurnPanelMaxHeight <points>` stands in for, or `nil`.
    private static let heightStandIn = DontBurnApp.launchArgument("DontBurnPanelMaxHeight")
        .flatMap(PanelHeightStandIn.height(from:))
    #else
    private static let heightStandIn: Double? = nil
    #endif

    /// The most the panel may be tall on `screen`, or else the main screen,
    /// see ``cap(visibleHeight:standIn:)``, or no cap without a screen.
    static func cap(on screen: NSScreen?) -> CGFloat {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return .infinity }
        return cap(visibleHeight: visible.height, standIn: heightStandIn)
    }
}

extension EnvironmentValues {
    /// The steps the panel takes to fit under its cap, none by default.
    @Entry var panelFit = PanelFit()
}

/// A panel's column under its cap: the top, the middle in one scroll view,
/// and the bottom, 20 pt apart as the panel's parts are. Under the cap only
/// the middle gives way, until the top and the bottom no longer fit on their
/// own: then the top scrolls with the middle, from its top, see
/// ``PanelFit/scrollsTop``, and its views and the middle's start afresh. With
/// no middle and room for the top there is no scroll view at all. It
/// measures itself and the lists that report themselves with
/// ``SwiftUI/View/panelRows(_:count:height:spacing:)``, and hands their
/// ``PanelFit`` down through the environment.
struct FittedColumn<Top: View, Middle: View, Bottom: View>: View {
    /// The most height the column may take.
    let room: CGFloat
    /// Whether the middle scrolls. The issue picker's list scrolls by
    /// itself, so it gives way with no scroll view around it.
    var scrolls = true
    /// Whether the workspaces may sit two by two and "Today" may show fewer
    /// rows: in the expanded panel only.
    var isExpanded = false
    /// The `id` of the middle's row to keep in view, such as the
    /// preselected length in "Break for", which Return starts, or `nil`.
    var shownRow: AnyHashable?
    /// The panel's room at the column's trailing edge, where the scroll bar
    /// sits, so it never covers a row and the rows keep their width while it shows.
    var gutter: CGFloat = 0
    @ViewBuilder let top: Top
    @ViewBuilder let middle: Middle
    @ViewBuilder let bottom: Bottom

    /// The column's size as drawn.
    @State private var size = CGSize.zero
    @State private var parts = PanelParts()
    /// Whether more of the middle waits below its scroll view, so its rows fade into the panel at the bottom.
    @State private var hasMoreBelow = false

    /// How far up the rows fade while more waits below: less than the 11 pt
    /// under the key cap of the shortest row, so no key of a row in view fades.
    private static var fadeHeight: CGFloat {
        10
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Group(subviews: top) { tops in
                Group(subviews: middle) { middles in
                    if scrolls, fit.scrollsTop {
                        // In the reading order, and the scroll opens at its top.
                        scrolling {
                            pinned(tops)
                            if !middles.isEmpty {
                                rows(middles)
                            }
                        }
                    } else {
                        pinned(tops)
                        // With no middle, nothing at all, so no gap either.
                        if !middles.isEmpty, scrolls {
                            scrolling { rows(middles) }
                        } else if !middles.isEmpty {
                            rows(middles)
                        }
                    }
                }
            }
            Group(subviews: bottom) { views in
                if !views.isEmpty {
                    pinnedStack(views).reportsHeight(\.bottom)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onPreferenceChange(PanelParts.self) { parts = $0 }
        .environment(\.panelFit, fit)
    }

    /// The top, each part at its full height, so only the middle gives way.
    @ViewBuilder private func pinned(_ views: SubviewsCollection) -> some View {
        if !views.isEmpty {
            pinnedStack(views).reportsHeight(\.top)
        }
    }

    private func pinnedStack(_ views: SubviewsCollection) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(views) { $0.fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func rows(_ views: SubviewsCollection) -> some View {
        VStack(alignment: .leading, spacing: 20) { views }.reportsHeight(\.middle)
    }

    /// The middle in one scroll view that is as tall as its rows while they
    /// fit, with no bounce then, and measured for the steps. It reaches into
    /// the gutter, and its rows keep the column's width, so its bar sits
    /// beside them, whether it overlays or takes room. It shows only while
    /// the rows scroll. While more waits below, the rows fade out over their
    /// last points, so a row there reads as cut off. The bar does not fade.
    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        let content = content()
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { content }
                    .frame(width: size.width > 0 ? size.width : nil, alignment: .leading)
                    .reportsHeight(\.rows)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators((parts.rows ?? 0) > (parts.viewport ?? 0) + 1 ? .automatic : .never)
            .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY < $0.contentSize.height - 1 } action: {
                hasMoreBelow = $1
            }
            .overlay(alignment: .bottomLeading) {
                // Into the panel's surface, over the rows and not the gutter. Not a mask, which
                // would draw the rows apart and change their edges even with nothing to fade.
                if hasMoreBelow {
                    LinearGradient(
                        colors: [Color.surface.opacity(0), Color.surface], startPoint: .top, endPoint: .bottom,
                    )
                    .frame(width: size.width, height: Self.fadeHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .padding(.trailing, -gutter)
            .reportsHeight(\.viewport)
            .onChange(of: shownRow, initial: true) {
                if let shownRow {
                    proxy.scrollTo(shownRow)
                }
            }
        }
    }

    /// The steps, from the column's height with nothing scrolled, and the
    /// top and the bottom with a middle of no height between them.
    private var fit: PanelFit {
        let scrolled = (parts.rows ?? 0) - (parts.viewport ?? 0)
        let present = [parts.top, parts.middle, parts.bottom].compactMap(\.self)
        let pinned = (parts.top ?? 0) + (parts.bottom ?? 0) + 20 * CGFloat(max(present.count - 1, 0))
        return PanelFit(
            room: room, height: size.height + scrolled, answers: parts.answers,
            workspaces: isExpanded ? parts.workspaces : nil, today: isExpanded ? parts.today : nil,
            moreHeight: PanelTodayList.rowHeight, pinned: present.isEmpty ? nil : pinned,
        )
    }
}

/// What a ``FittedColumn`` measures in itself: the lists the steps can make
/// shorter, as each reports itself, and its scroll view and the rows in it.
/// A part that is not drawn is `nil`.
struct PanelParts: PreferenceKey, Equatable {
    /// The answers about time away.
    var answers: PanelFit.Rows?
    /// The workspace rows.
    var workspaces: PanelFit.Rows?
    /// The rows of "Today".
    var today: PanelFit.Rows?
    /// The height of the scroll view.
    var viewport: CGFloat?
    /// The height of the rows in the scroll view.
    var rows: CGFloat?
    /// The heights of the top, the middle and the bottom, each `nil` when empty.
    var top: CGFloat?
    var middle: CGFloat?
    var bottom: CGFloat?

    static let defaultValue = PanelParts()

    static func reduce(value: inout PanelParts, nextValue: () -> PanelParts) {
        let next = nextValue()
        value.answers = next.answers ?? value.answers
        value.workspaces = next.workspaces ?? value.workspaces
        value.today = next.today ?? value.today
        value.viewport = next.viewport ?? value.viewport
        value.rows = next.rows ?? value.rows
        value.top = next.top ?? value.top
        value.middle = next.middle ?? value.middle
        value.bottom = next.bottom ?? value.bottom
    }
}

private extension View {
    /// Reports this view's height to its ``FittedColumn`` as `part`.
    func reportsHeight(_ part: WritableKeyPath<PanelParts, CGFloat?>) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: PanelParts.self, value: {
                    var parts = PanelParts()
                    parts[keyPath: part] = proxy.size.height
                    return parts
                }())
            }
        }
    }
}

extension View {
    /// Reports this list to its ``FittedColumn`` as `part`: `count` items,
    /// in rows `height` tall and `spacing` apart with room for everything,
    /// and the height it is drawn at now.
    func panelRows(
        _ part: WritableKeyPath<PanelParts, PanelFit.Rows?>, count: Int, height: CGFloat, spacing: CGFloat,
    ) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: PanelParts.self, value: {
                    var parts = PanelParts()
                    parts[keyPath: part] = PanelFit.Rows(
                        count: count, height: height, spacing: spacing, drawn: proxy.size.height,
                    )
                    return parts
                }())
            }
        }
    }
}

/// `count` rows, one per line, or two by two, line by line, so VoiceOver
/// reads them in the same order either way. An odd last row keeps half the width.
struct PanelRows<Row: View>: View {
    let count: Int
    var inPairs = false
    var spacing: CGFloat = 8
    @ViewBuilder let row: (Int) -> Row

    var body: some View {
        VStack(spacing: spacing) {
            if inPairs {
                ForEach(Array(stride(from: 0, to: count, by: 2)), id: \.self) { first in
                    HStack(spacing: spacing) {
                        row(first)
                        if first + 1 < count {
                            row(first + 1)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                        }
                    }
                }
            } else {
                ForEach(0 ..< count, id: \.self) { row($0) }
            }
        }
    }
}

/// A column at least `minimum` tall, never taller than its content beyond
/// that, nor than `maximum`, at the top, whatever room it is offered. So its
/// least, ideal and most heights are one, and a window around it follows
/// the content both ways: a scroll view or a frame that may grow would keep
/// the window at its tallest after a page shrinks, and one that may shrink
/// would keep it at its shortest after a page grows. As the expanded panel's
/// timer column, its scroll view neither stretches nor passes the cap.
struct ColumnHeight: Layout {
    var minimum: CGFloat = 0
    var maximum = CGFloat.infinity

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let column = subviews.first else { return .zero }
        let ideal = column.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: ideal.width, height: min(max(ideal.height, minimum), maximum))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard let column = subviews.first else { return }
        let ideal = column.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        column.place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: min(ideal.height, bounds.height)),
        )
    }
}

extension View {
    /// The panel at its content's height, at most `cap`, see ``ColumnHeight``.
    func panelHeight(atMost cap: CGFloat) -> some View {
        ColumnHeight(maximum: cap) { self }
    }
}
