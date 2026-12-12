import Foundation

/// How the panel fits on the screen it opens on, the owner's answers on card
/// #186: at most ``cap(visibleHeight:standIn:)`` tall, and while it would
/// still be taller with room for everything, it takes less room per item
/// first, in this order, and only then scrolls:
///
/// 1. the four answers about time away sit two by two;
/// 2. in the expanded panel, the workspaces sit two by two;
/// 3. in the expanded panel, "Today" shows fewer rows, at least
///    ``todayMinimum``, with a "+N more" row under them.
///
/// Each step is taken only while the panel would still pass its cap after
/// the steps before it. The steps are chosen from the height the panel has
/// with no step, and what each step saves, never from the height it has
/// after a step, so a step never undoes itself and the panel never flips
/// between two layouts. With room for everything it takes no step.
///
/// Only while the parts that stay in place no longer fit under the cap on
/// their own, after the steps, they scroll with the rest, and only the
/// footer stays, see ``scrollsTop``. The owner's rule of 12 Dec 2026.
public struct PanelFit: Equatable, Sendable {
    /// The room kept free between the panel and the screen's visible edges.
    public static let margin = 12.0
    /// The most rows the expanded panel's "Today" shows with room for them.
    public static let todayLimit = 5
    /// The fewest rows "Today" keeps when it is made shorter.
    public static let todayMinimum = 2

    /// A list the steps can make shorter, as it is drawn now: how many items
    /// it holds, how tall each row of it is and the room between two rows
    /// with room for everything, and how tall it is drawn now, whatever
    /// steps it took.
    public struct Rows: Equatable, Sendable {
        /// How many items the list holds, those "Today" does not show too.
        public var count: Int
        /// How tall one row is with room for everything.
        public var height: Double
        /// The room between two rows.
        public var spacing: Double
        /// How tall the list is drawn now.
        public var drawn: Double

        /// A list of `count` items, in rows `height` tall and `spacing`
        /// apart with room for everything, drawn `drawn` tall now.
        public init(count: Int, height: Double, spacing: Double, drawn: Double) {
            self.count = count
            self.height = height
            self.spacing = spacing
            self.drawn = drawn
        }

        /// How tall `rows` of its rows are, with the room between them.
        func height(ofRows rows: Int) -> Double {
            rows > 0 ? Double(rows) * height + Double(rows - 1) * spacing : 0
        }

        /// What sitting two by two saves: half the rows, rounded down, and the room after each.
        var pairingSaves: Double {
            Double(count / 2) * (height + spacing)
        }
    }

    /// Whether the four answers about time away sit two by two.
    public private(set) var pairsAnswers = false
    /// Whether the workspaces sit two by two.
    public private(set) var pairsWorkspaces = false
    /// How many rows "Today" shows, with a "+N more" row under them for the
    /// rest, or `nil` for up to ``todayLimit`` and no such row.
    public private(set) var todayRows: Int?

    /// Whether the parts that stay in place scroll with the rest, from the
    /// top, so only the footer stays: when, with the answers as the steps
    /// draw them, they no longer fit in the room on their own. It is chosen
    /// from their height with no step, so it never switches back and forth.
    public private(set) var scrollsTop = false

    /// The panel with room for everything: no step taken.
    public init() {}

    /// The steps for a panel whose content may be `room` tall, and is
    /// `height` tall now with nothing scrolled, with the steps it took. The
    /// lists are as drawn in it, `answers` the answers about time away,
    /// `workspaces` the workspace rows, and `today` the rows of "Today", each
    /// `nil` when the panel does not show it or may not make it shorter. The
    /// "+N more" row is `moreHeight` tall, and `today.spacing` apart from the
    /// rows above it. `pinned` is the height the parts that stay in place
    /// take now, with the room between them, the footer and `answers`
    /// included, and nothing between them that scrolls, or `nil` for none.
    public init(
        room: Double, height: Double, answers: Rows?, workspaces: Rows?, today: Rows?, moreHeight: Double,
        pinned: Double? = nil,
    ) {
        let lists = [answers, workspaces, today].compactMap(\.self)
        let natural = height - lists.map(\.drawn).reduce(0, +)
            + (answers.map { $0.height(ofRows: $0.count) } ?? 0)
            + (workspaces.map { $0.height(ofRows: $0.count) } ?? 0)
            + (today.map { $0.height(ofRows: min($0.count, Self.todayLimit)) } ?? 0)
        var over = natural - room
        if over > 0, let answers, answers.pairingSaves > 0 {
            pairsAnswers = true
            over -= answers.pairingSaves
        }
        if over > 0, let workspaces, workspaces.pairingSaves > 0 {
            pairsWorkspaces = true
            over -= workspaces.pairingSaves
        }
        if over > 0, let today {
            todayRows = Self.todayRows(today, over: over, moreHeight: moreHeight)
        }
        if let pinned {
            let answersNow = answers?.drawn ?? 0
            let answersAfter = answers.map { $0.height(ofRows: $0.count) - (pairsAnswers ? $0.pairingSaves : 0) }
            scrollsTop = pinned - answersNow + (answersAfter ?? 0) > room
        }
    }

    /// How many rows of `today` to keep, with the "+N more" row of
    /// `moreHeight` under them, so the panel passes its cap by `over` no
    /// more: the most that fit, or else ``todayMinimum``, or `nil` when no
    /// fewer rows save anything.
    private static func todayRows(_ today: Rows, over: Double, moreHeight: Double) -> Int? {
        let shown = min(today.count, todayLimit)
        let natural = today.height(ofRows: shown)
        let cuts = stride(from: shown - 1, through: todayMinimum, by: -1).map { rows in
            (rows: rows, saves: natural - today.height(ofRows: rows) - today.spacing - moreHeight)
        }
        if let fits = cuts.first(where: { $0.saves >= over }) {
            return fits.rows
        }
        return cuts.last.flatMap { $0.saves > 0 ? $0.rows : nil }
    }

    /// The most the panel may be tall: the visible height of the screen it
    /// opens on, without the menu bar and the Dock, or `standIn` when that is
    /// smaller, less ``margin``.
    public static func cap(visibleHeight: Double, standIn: Double? = nil) -> Double {
        min(visibleHeight, standIn ?? visibleHeight) - margin
    }
}
