import DontBurnCore
import SwiftUI

// What a timeline item says, on Today's timeline, in its list and in the
// panel's "Today". Meeting titles are shown, never logged.

extension DayTimeline.Item {
    /// The meeting's title, or the workspace's name.
    var title: String {
        switch kind {
        case let .meeting(meeting): meeting.title.shownName
        case .entry, .runningBlock: workspace?.name.shownName ?? ""
        }
    }

    /// Whether it comes from a calendar.
    var isMeeting: Bool {
        if case .meeting = kind {
            return true
        }
        return false
    }

    /// How the issue of the block or the entry reads, see
    /// ``DontBurnCore/Issue/words(in:)``, or `nil` for none and for a meeting.
    private var issue: IssueWords? {
        switch kind {
        case .meeting: nil
        case let .runningBlock(block, _): block.issueLink?.issue.words(in: block.project)
        case let .entry(entry): entry.entry.issueLink?.issue.words(in: entry.entry.project)
        }
    }

    /// Where a meeting comes from, as the prototype says it: "Globex
    /// calendar" for a calendar of a workspace, otherwise "Meeting", and
    /// "Globex calendar, not counted" while its workspace is off, or
    /// "Meeting, not counted" with no workspace while every workspace is.
    /// "Counted for Acme" once a meeting slot counts it in Acme's plan.
    private var meetingSource: Text {
        if !isCounted {
            return workspace.map { Text("\($0.name.shownName) calendar, not counted") } ?? Text("Meeting, not counted")
        }
        if let countedFor = offer?.countedFor {
            return Text("Counted for \(countedFor.name.shownName)")
        }
        return workspace.map { Text("\($0.name.shownName) calendar") } ?? Text("Meeting")
    }

    /// Under the title in the panel's "Today": where a meeting comes from,
    /// or "ACM-412, running", or "paused" for a paused block with no issue.
    var panelDetail: Text {
        switch kind {
        case .meeting: meetingSource
        case let .runningBlock(_, status):
            switch status.state {
            case .paused: issue.map { Text("\($0.name), paused") } ?? Text("paused")
            case .onBreak: issue.map { Text("\($0.name), on a break") } ?? Text("on a break")
            default: issue.map { Text("\($0.name), running") } ?? Text("running")
            }
        case let .entry(entry): Text(entry.entry.kind.name)
        }
    }

    /// The running block's state as the compact panel says it, with the time
    /// its countdown shows: "running, 1:24 left", "paused, 1:24 left", or on
    /// a break the break's time, "on a break, 0:04 left". `nil` for the rest.
    var blockStatus: Text? {
        guard case let .runningBlock(_, status) = kind else { return nil }
        return Self.blockStatus(status)
    }

    private static func blockStatus(_ status: TimerStatus) -> Text {
        let left = MenuBarLabel.hoursAndMinutes(status.countdownLeft ?? 0)
        return switch status.state {
        case .paused: Text("paused, \(left) left")
        case .onBreak: Text("on a break, \(left) left")
        default: Text("running, \(left) left")
        }
    }

    /// Beside the title on the timeline: where a meeting comes from, or the
    /// issue's key and title, or nothing for a block or an entry with no issue.
    var timelineDetail: Text? {
        if isMeeting {
            return meetingSource
        }
        return issue.map { Text(verbatim: $0.line()) }
    }

    /// Grey for a meeting, the workspace's color for the rest.
    var barColor: Color {
        if case .meeting = kind {
            return Color.muted
        }
        return workspace?.color.color ?? Color.muted
    }

    /// What VoiceOver reads on the timeline and in the list: ``spokenLabel``,
    /// then ", not tracked" for a meeting that can be added, or ", not
    /// going" for one he is not going to.
    var spokenStatusLabel: Text {
        if isNotTracked {
            return Text("\(spokenLabel), not tracked")
        }
        return isSkipped ? Text("\(spokenLabel), not going") : spokenLabel
    }

    /// What VoiceOver reads: what it is, its start and end, and its title,
    /// and "counted for Acme" once a meeting slot counts it.
    var spokenLabel: Text {
        switch kind {
        case let .meeting(meeting):
            let from = timeOfDay(meeting.start), until = timeOfDay(meeting.end)
            if let countedFor = offer?.countedFor {
                return Text("Meeting from \(from) to \(until), \(title), counted for \(countedFor.name.shownName)")
            }
            if let workspace, !isCounted {
                return Text("Meeting from \(from) to \(until), \(title), \(workspace.name.shownName), not counted")
            }
            if let workspace {
                return Text("Meeting from \(from) to \(until), \(title), \(workspace.name.shownName)")
            }
            if !isCounted {
                return Text("Meeting from \(from) to \(until), \(title), not counted")
            }
            return Text("Meeting from \(from) to \(until), \(title)")
        case let .runningBlock(block, status):
            let from = timeOfDay(block.plannedStart), until = timeOfDay(status.plannedEnd ?? end)
            return Text("\(title) from \(from) to \(until), \(Self.blockStatus(status))")
        case let .entry(entry):
            let until = entry.isRunning ? String(localized: "now") : timeOfDay(end)
            return Text("\(title), \(Text(entry.entry.kind.name)) from \(timeOfDay(start)) to \(until)")
        }
    }
}

extension IssueWords {
    /// What stands in an issue's key's place where one name fits: the key,
    /// or the title of an own task with no reference.
    var name: String {
        key ?? title
    }

    /// The key and the title on one line, `separator` apart, or either alone.
    func line(separator: String = " ") -> String {
        [key, title].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: separator)
    }
}
