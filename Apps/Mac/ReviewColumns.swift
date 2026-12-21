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
