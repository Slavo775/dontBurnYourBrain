import DontBurnCore
import SwiftData
import SwiftUI

/// The compact panel: the timer, the needs-you strip on the main page while
/// a session waits, and today's tracked time below them. At most as tall as
/// its cap: the needs-you strip scrolls with the page's middle, and the
/// footer stays at the bottom.
struct CompactPanelView: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    let needsYou: NeedsYou

    var body: some View {
        FittedColumn(
            room: navigation.heightCap - 40, scrolls: navigation.page != .issue,
            shownRow: navigation.shownRow(countdown), gutter: 20,
        ) {
            TimerPart(countdown: countdown, navigation: navigation, sessions: needsYou.column, section: .top)
        } middle: {
            TimerPart(countdown: countdown, navigation: navigation, sessions: needsYou.column, section: .middle)
            // Under the actions, so they keep their places. The expanded panel lists the sessions instead.
            if navigation.page == .main, !needsYou.rows.isEmpty {
                NeedsYouStrip(needsYou: needsYou, navigation: navigation)
            }
        } bottom: {
            TimerPart(countdown: countdown, navigation: navigation, sessions: needsYou.column, section: .bottom)
            if let tracked = countdown.panel?.trackedToday ?? countdown.trackedToday {
                PanelFooter(tracked: tracked, countdown: countdown)
            }
        }
        .padding(20)
        .frame(width: 328, alignment: .leading)
        .panelSurface()
        .panelHeight(atMost: navigation.heightCap)
    }
}

/// The running block or break, its four quick actions and End block, the list
/// of workspaces to switch to, the break's lengths, the issue picker, the
/// question before a start for a workspace that is off, or, when nothing runs,
/// the quick start list, the day off, and the custom block form. A start by the
/// plan to undo, then a question about time away, or else one about a meeting,
/// wait above the main page. The compact panel's content, and the expanded
/// panel's left column, each `section` of it in its place, see ``FittedColumn``.
struct TimerPart: View {
    let countdown: Countdown
    let navigation: PanelNavigation
    /// The sessions, whose issues and trackers the issue picker offers.
    let sessions: SessionColumn
    let section: PanelSection

    var body: some View {
        if section == .top, navigation.page == .main {
            if let started = countdown.undoableStart {
                PlanStartLine(start: started.start, end: started.end) { countdown.undoPlanStart() }
            }
            if let away = countdown.away?.timeAway {
                // At the top, where he looks first when he opens the panel.
                AwayQuestionView(away: away, countdown: countdown, navigation: navigation, sessions: sessions)
            } else {
                // One question at a time, so the panel never grows by two.
                MeetingQuestionView(countdown: countdown, navigation: navigation, sessions: sessions)
            }
        }
        if navigation.page == .issue, let picker = navigation.issuePicker {
            if section == .middle {
                IssuePickerView(
                    picker: picker, close: navigation.closeIssuePicker, take: navigation.takeIssueRow,
                    isForSession: false, intro: navigation.issueIntro,
                )
                // The list scrolls inside a fixed height, so the panel does not grow with it, and less under the cap.
                .frame(minHeight: 0, idealHeight: 360, maxHeight: 360)
            }
        } else if navigation.page == .breakLength {
            BreakLengthList(
                countdown: countdown, navigation: navigation, picks: countdown.recentBreakNotes, section: section,
            )
        } else if navigation.page == .confirmStart, let pending = navigation.pendingStart {
            ConfirmStartView(pending: pending, countdown: countdown, navigation: navigation, section: section)
        } else if let panel = countdown.panel {
            if navigation.page == .switching {
                WorkspaceList(title: "Switch to", countdown: countdown, navigation: navigation, section: section)
            } else if section == .top {
                RunningBlock(panel: panel, countdown: countdown, navigation: navigation, sessions: sessions)
            }
        } else if navigation.page == .customBlock {
            CustomBlockForm(countdown: countdown, navigation: navigation, sessions: sessions, section: section)
        } else if countdown.hasStore, countdown.workspaces.isEmpty {
            NoWorkspaces(navigation: navigation, section: section)
        } else if countdown.dayOff.isQuiet {
            DayOffPart(countdown: countdown, navigation: navigation, section: section)
        } else {
            WorkspaceList(title: "Nothing running", countdown: countdown, navigation: navigation, section: section)
        }
        if section == .middle, countdown.panel != nil, countdown.alerts?.isAskingPermission == true {
            // Below the actions, so they keep their places.
            Text("Allow notifications for blocks, breaks and agents")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The header, the countdown, the strip, the four quick actions and End
/// block. A break with no block has the cup and its note, or "Break", for a
/// header, and no End block.
private struct RunningBlock: View {
    let panel: CompactPanel
    let countdown: Countdown
    let navigation: PanelNavigation
    let sessions: SessionColumn

    var body: some View {
        HStack(spacing: 10) {
            if panel.state == .idleBreak {
                // Muted, like the strip on a break: no workspace, so no strong colour.
                Image(systemName: "cup.and.heat.waves")
                    .foregroundStyle(Color.muted)
                    .accessibilityHidden(true)
                if let note = panel.note.shownNote {
                    // One line, cut, with the whole note on hover and to VoiceOver.
                    Text(verbatim: note)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .help(Text(verbatim: note))
                        .accessibilityLabel(Text("Break, \(note)"))
                } else {
                    Text("Break")
                        .font(.system(size: 15, weight: .semibold))
                }
            } else {
                WorkspaceDot(color: panel.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(panel.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    // There while a block runs, unless its project's time is not tracked and it
                    // names no issue. The header's height keeps the actions below in place either way.
                    if panel.showsIssue {
                        BlockIssueLine(issue: panel.issue) {
                            navigation.openBlockIssuePicker(countdown: countdown, sessions: sessions)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            ExpandButton(navigation: navigation)
        }
        .frame(minHeight: 36)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(panel.clock)
                    .font(.system(size: 54, weight: .semibold, design: .rounded))
                Text(panel.seconds)
                    .font(.system(size: 27, weight: .medium, design: .rounded))
                    .opacity(0.5)
            }
            .monospacedDigit()
            .opacity(panel.state == .paused ? 0.45 : 1)
            .accessibilityElement(children: .combine)

            // One line, so a long workspace name never pushes the actions.
            Text(line)
                .foregroundStyle(Color.muted)
                .lineLimit(1)

            ZStack {
                Color.sunken
                (panel.state.isBreak ? Color.muted : panel.color.color)
                    .scaleEffect(x: panel.progress, anchor: .leading)
                BreakGaps(gaps: panel.gaps)
            }
            .frame(height: 8)
            .clipShape(.rect(cornerRadius: 4))
            .padding(.top, 6)
            .accessibilityHidden(true)
        }

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                QuickButton(
                    panel.state == .paused ? "Resume" : "Pause",
                    symbol: panel.state == .paused ? "play.fill" : "pause.fill",
                ) {
                    countdown.perform(.pauseOrResume)
                }
                .disabled(!QuickAction.pauseOrResume.isAvailable(in: panel.state))
                QuickButton(
                    breakTitle,
                    symbol: panel.dueBreakMinutes == nil ? "cup.and.heat.waves" : "cup.and.heat.waves.fill",
                ) {
                    navigation.takeBreak(with: countdown)
                }
                .accessibilityLabel(panel.dueBreakMinutes.map { "Break now, \($0) minutes" } ?? breakTitle)
                .disabled(!QuickAction.breakOrEndBreak.isAvailable(in: panel.state))
                Button {
                    countdown.perform(.extend)
                } label: {
                    VStack(spacing: 6) {
                        Text(verbatim: "+15")
                            .font(.system(size: 16, weight: .semibold))
                            .monospacedDigit()
                            .frame(height: 18)
                        Text("min")
                    }
                }
                .buttonStyle(QuickButtonStyle())
                .accessibilityLabel("Add 15 minutes")
                QuickButton("Switch", symbol: "arrow.left.arrow.right") {
                    navigation.page = .switching
                }
                // With no workspace there is nothing to switch to.
                .disabled(countdown.workspaces.isEmpty)
            }

            // Under the four actions, so they keep their places. Outlined like
            // "Custom block", so it reads quieter than the four.
            if panel.state.hasBlock {
                Button {
                    countdown.endBlock()
                } label: {
                    StartRow(key: "E", isGhost: true) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.muted)
                            .frame(width: 10)
                        Text("End block")
                            .fontWeight(.medium)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End block")
            }
        }
    }

    /// Break's word. While a planned break is due it starts at once, and the
    /// word says so, with the cup filled in.
    private var breakTitle: LocalizedStringKey {
        if panel.dueBreakMinutes != nil {
            return "Break now"
        }
        return panel.state.isBreak ? "End break" : "Break"
    }

    private var line: LocalizedStringKey {
        switch panel.line {
        case let .leftOf(length): "left of \(length)"
        case .breakIn(let length, minutes: 0): "left of \(length), break in less than 1 min"
        case let .breakIn(length, minutes): "left of \(length), break in \(minutes) min"
        case let .breakDue(length, minutes): "left of \(length), \(minutes) min break due"
        case .paused: "Paused"
        case let .onBreak(name): name.isEmpty ? "On a break, then back to work" : "On a break, then back to \(name)"
        case let .rhythmBreak(minutes, name): Self.breakLine(minutes, returnTo: name)
        case let .rhythmBreakThenPaused(minutes): "\(minutes) min break, then paused"
        case .idleBreak: "No block running"
        }
    }

    /// A workspace may have an empty name, and the line then names none.
    private static func breakLine(_ minutes: Int, returnTo name: String) -> LocalizedStringKey {
        name.isEmpty ? "\(minutes) min break, then back to work" : "\(minutes) min break, then back to \(name)"
    }
}

/// The pale gaps that mark the breaks in the strip, as the prototype's `nt`.
private struct BreakGaps: View {
    let gaps: [ClosedRange<Double>]

    var body: some View {
        GeometryReader { strip in
            ForEach(Array(gaps.enumerated()), id: \.offset) { _, gap in
                Color.breakGap.opacity(0.62)
                    .frame(width: (gap.upperBound - gap.lowerBound) * strip.size.width)
                    .offset(x: gap.lowerBound * strip.size.width)
            }
        }
    }
}

/// One of the four quick action buttons: an icon over a word.
private struct QuickButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .frame(height: 18)
                Text(title)
            }
        }
        .buttonStyle(QuickButtonStyle())
    }
}

private struct QuickButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(configuration.isPressed ? Color.line : Color.sunken, in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

#Preview("Running") {
    CompactPanelView(countdown: .preview(.running), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Paused") {
    CompactPanelView(countdown: .preview(.paused), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("On a break") {
    CompactPanelView(countdown: .preview(.onBreak), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Rhythm") {
    CompactPanelView(countdown: .preview(.rhythm), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Break due") {
    CompactPanelView(countdown: .preview(.rhythmDue), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Planned break") {
    CompactPanelView(countdown: .preview(.rhythmBreak), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Time away") {
    CompactPanelView(countdown: .preview(.away), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Break with nothing running") {
    CompactPanelView(countdown: .preview(.idleBreak), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Break for") {
    let navigation = PanelNavigation()
    navigation.page = .breakLength
    return CompactPanelView(countdown: .preview(.running), navigation: navigation, needsYou: .preview(.empty))
}

#Preview("Needs you") {
    CompactPanelView(countdown: .preview(.running), navigation: PanelNavigation(), needsYou: .preview(.list))
}

#Preview("Several need you") {
    CompactPanelView(countdown: .preview(.idle), navigation: PanelNavigation(), needsYou: .preview(.many))
}

#Preview("Nothing running") {
    CompactPanelView(countdown: .preview(.idle), navigation: PanelNavigation(), needsYou: .preview(.empty))
}

#Preview("Custom block") {
    let countdown = Countdown.preview(.idle)
    let navigation = PanelNavigation()
    navigation.openCustomBlock(countdown.workspaces)
    return CompactPanelView(countdown: countdown, navigation: navigation, needsYou: .preview(.empty))
}

#Preview("Switch to") {
    let navigation = PanelNavigation()
    navigation.page = .switching
    return CompactPanelView(countdown: .preview(.running), navigation: navigation, needsYou: .preview(.empty))
}

#Preview("No workspaces") {
    // An empty store in memory: the panel leads to Settings.
    CompactPanelView(
        countdown: Countdown(container: try? ModelStore.inMemory(), fixedTime: .now),
        navigation: PanelNavigation(),
        needsYou: .preview(.empty),
    )
}

#Preview("No store") {
    CompactPanelView(
        countdown: Countdown(container: nil, fixedTime: .now), navigation: PanelNavigation(),
        needsYou: .preview(.empty),
    )
}
