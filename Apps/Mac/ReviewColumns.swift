import DontBurnCore
import SwiftUI

/// The prototype's review columns: the switch, the task, the tracked time,
/// what goes to the tracker, and the comment. The task and the comment share
/// what is left of the width.
///
/// Narrower than ``wideFrom``, a row takes two lines: the switch, the task
/// and the tracked time, then, under the task, what goes to the tracker and
/// the comment. The header names both lines.
enum ReviewColumns {
    static let spacing: CGFloat = 16
    static let check: CGFloat = 20
    static let tracked: CGFloat = 96
    static let toTracker: CGFloat = 170
    /// What goes to the tracker on a narrow row's second line: the hours
    /// with − and + and their difference, so the comment keeps its whole
    /// prompt at 601 pt, also with scroll bars always shown.
    static let narrowToTracker: CGFloat = 150
    /// What the task and the comment each keep in a wide row: the key with
    /// its dot and chevron beside a title cut at the end, and a comment field
    /// about as wide as its prompt.
    static let flexible: CGFloat = 112
    /// The rows' width from which every column fits on one line: 574 pt, a
    /// window of 840 pt with the sidebar and overlay scroll bars. From there
    /// the toolbar also has room for its sentence.
    static let wideFrom: CGFloat = check + tracked + toTracker + 4 * spacing + 2 * flexible

    static func header(isNarrow: Bool) -> some View {
        Group {
            if isNarrow {
                // The rows' two lines, each label over its column.
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .lastTextBaseline, spacing: spacing) {
                        Color.clear.frame(width: check, height: 1)
                        Text("Task").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        Text("Tracked").frame(width: tracked, alignment: .trailing)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: spacing) {
                        Text("Goes to the tracker").frame(width: narrowToTracker, alignment: .leading)
                        Text("Comment for the tracker").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, check + spacing)
                }
            } else {
                HStack(alignment: .lastTextBaseline, spacing: spacing) {
                    Color.clear.frame(width: check, height: 1)
                    Text("Task").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    Text("Tracked").frame(width: tracked, alignment: .trailing)
                    Text("Goes to the tracker").frame(width: toTracker, alignment: .leading)
                    Text("Comment for the tracker").frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        // Two lines rather than cut, while the window is narrower than the prototype's.
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.muted)
        .padding(.bottom, 6)
        .frame(minHeight: 30, alignment: .bottom)
        // Each row's controls and numbers name what they are.
        .accessibilityHidden(true)
    }
}

/// A review row's five columns, in ``ReviewRow``'s order: the switch, the
/// task, the tracked time, what goes to the tracker and the comment. Wide,
/// they stand on one line, centred on each other as an `HStack` puts them,
/// and the task and the comment share what is left. Narrow, the first three
/// make the first line, and the last two the second, under the task, at
/// their tops. One layout for both, so a field keeps its focus and what is
/// half typed in it when the rows cross ``ReviewColumns/wideFrom``.
struct ReviewRowLayout: Layout {
    var isNarrow: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let frames = frames(width: proposal.width ?? 0, of: subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, of: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size),
            )
        }
    }

    /// Where each column goes in a row `width` wide.
    private func frames(width: CGFloat, of subviews: Subviews) -> [CGRect] {
        // ReviewRow always passes the five columns.
        guard subviews.count == 5 else { return [] }
        let check = ReviewColumns.check
        let tracked = ReviewColumns.tracked
        let spacing = ReviewColumns.spacing
        if isNarrow {
            let indent = check + spacing
            let toTracker = ReviewColumns.narrowToTracker
            let first = line(
                subviews[0 ..< 3], widths: [check, max(0, width - indent - spacing - tracked), tracked],
                from: 0, at: 0, isCentred: true,
            )
            let second = line(
                subviews[3 ..< 5], widths: [toTracker, max(0, width - indent - toTracker - spacing)],
                from: indent, at: first.height + 8, isCentred: false,
            )
            return first.frames + second.frames
        }
        let toTracker = ReviewColumns.toTracker
        let shared = max(0, (width - check - tracked - toTracker - 4 * spacing) / 2)
        return line(
            subviews[0 ..< 5], widths: [check, shared, tracked, toTracker, shared], from: 0, at: 0, isCentred: true,
        ).frames
    }

    /// The frames of `subviews` side by side from `start`, `widths` wide, on
    /// a line whose top is at `top`, centred on each other or at the line's
    /// top, and the line's height.
    private func line(
        _ subviews: Subviews, widths: [CGFloat], from start: CGFloat, at top: CGFloat, isCentred: Bool,
    ) -> (frames: [CGRect], height: CGFloat) {
        let heights = zip(subviews, widths).map { subview, width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        let height = heights.max() ?? 0
        var left = start
        var frames: [CGRect] = []
        for (width, subviewHeight) in zip(widths, heights) {
            let offset = isCentred ? (height - subviewHeight) / 2 : 0
            frames.append(CGRect(x: left, y: top + offset, width: width, height: subviewHeight))
            left += width + ReviewColumns.spacing
        }
        return (frames, height)
    }
}

/// A project's rows start under its workspace's and its own name, in the
/// prototype's style for a group in a list. Proposed uses it too.
struct ProjectHeading: View {
    let workspace: Workspace
    let project: Project

    var body: some View {
        Text("\(workspace.name.shownName) · \(project.name.shownName)")
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.muted)
            .lineLimit(1)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}
