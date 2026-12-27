import DontBurnCore
import SwiftUI

/// One item on the timeline, as the prototype's `b`: a 4 pt bar in its
/// color on a pale tint of it, and one line with the title, what it is, and
/// its status at the end. A short item centres the line, and one too short
/// for it shows the bar and the tint alone. A meeting that offers "Add as
/// meeting" is never drawn that short, so its button always shows. In a
/// narrow lane, a meeting about 55 minutes or taller puts its button on a
/// second line once the whole title no longer fits beside "Add", and a
/// shorter one shows the button's icon instead. A meeting
/// that neither was added nor is counted offers "Not going" in its menu and
/// to VoiceOver. One he is not going to is drawn behind, see ``SkippedMeetingItem``.
///
/// An entry's or the running block's note is a muted line under the title
/// where two lines fit, and in the running item only on one side of now.
/// Where only one line fits, it follows the issue on that line, and goes
/// first when the lane is narrow. Too short for a line, it shows only on
/// hover and to VoiceOver, which read it whole.
///
/// An entry whose row of the day's review has an issue offers "Log to
/// KEY…" in its context menu and to VoiceOver, and says "logged" at its end
/// while that row is in the tracker as it is here, see ``DayReview``. An
/// added meeting offers it to VoiceOver for each row its entries lie in, see
/// ``MeetingLogs``, and the timeline puts them in its menu.
struct TimelineItemView: View {
    let item: DayTimeline.Item
    let status: Text?
    /// The running block's part above now, drawn stronger.
    let elapsed: CGFloat
    let height: CGFloat
    /// A meeting's button at its end, Add, Count or Remove, or `nil`.
    let adding: AddMeeting?
    /// A meeting's marks, "Not going" and "Not going to any", or `nil`.
    var attendance: MeetingAttendance?
    /// Whether the timeline's keys chose it, with the focus there or not, which VoiceOver says.
    var isSelected = false

    /// The shown day's review, which marks an entry "logged" and offers "Log to KEY…".
    @Environment(\.dayReview) private var dayReview

    /// The height of the line of text, at 12.5 pt.
    private static let lineHeight: CGFloat = 15
    /// The least room between the text and the line at now, or the item's edge.
    private static let margin: CGFloat = 3
    /// The least width of the running block's status with its gap: two letters and "…".
    private static let leastStatus: CGFloat = 33
    /// The least height whose title may wrap: two lines and a top-aligned item's room, about 55 minutes.
    private static let twoLines: CGFloat = 40

    /// Where the running item's text, `lines` lines of it, starts, so the
    /// line at now never crosses it: below the part that is over, as the
    /// prototype puts it, or above that part when there is no room below,
    /// centred in it. `nil` when neither part has room, and for an item with
    /// no part over.
    static func runningTextTop(height: CGFloat, elapsed: CGFloat, lines: CGFloat = 1) -> CGFloat? {
        guard elapsed > 0 else { return nil }
        let text = lines * lineHeight
        let below = height - elapsed - 1
        let above = elapsed - 1
        if below >= text + 2 * margin {
            return elapsed + 1 + min(9, (below - text) / 2)
        }
        if above >= text + 2 * margin {
            return min(8, (above - text) / 2)
        }
        return nil
    }

    /// Whether a running item shows its text but has no room for it on
    /// either side of now, so it is drawn over the line at now.
    static func coversNow(height: CGFloat, elapsed: CGFloat) -> Bool {
        elapsed > 0 && height >= 14 && runningTextTop(height: height, elapsed: elapsed) == nil
    }

    var body: some View {
        let note = item.note
        let log = dayReview?.entryLog(for: item)
        // The note under the title where two lines fit, in the running item on one side of now.
        let twoLinesTop = note == nil ? nil : Self.runningTextTop(height: height, elapsed: elapsed, lines: 2)
        let notesBelow = note != nil && height >= Self.twoLines && (elapsed == 0 || twoLinesTop != nil)
        let runningTop = notesBelow ? twoLinesTop : Self.runningTextTop(height: height, elapsed: elapsed)
        // Meetings centre their line in the prototype, whatever their length. A running item
        // centres it only when it has no room on either side of now, and then covers the line.
        let isCentred = elapsed > 0 ? runningTop == nil : height < 32 || item.isMeeting
        let corner = min(8, height / 2)
        ZStack(alignment: isCentred ? .leading : .topLeading) {
            // The tint is the item's own view, so one too short for its line still shows.
            Color.surface
            if item.isCounted {
                item.barColor.opacity(0.14)
            } else {
                // A meeting of a workspace that is off, hatched as the prototype's `b.off`. Its words say so too.
                Hatching(color: item.barColor)
            }
            item.barColor.opacity(0.2)
                .frame(height: elapsed)
                .frame(maxHeight: .infinity, alignment: .top)
            if height >= 14 {
                VStack(alignment: .leading, spacing: 0) {
                    if let adding, height >= Self.twoLines {
                        meetingLines(adding, isLogged: log?.isLogged == true)
                    } else {
                        line(inlineNote: notesBelow ? nil : note, isLogged: log?.isLogged == true)
                    }
                    if notesBelow, let note {
                        Text(verbatim: note)
                            .foregroundStyle(Color.muted)
                    }
                }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, runningTop ?? (isCentred ? 0 : max(8, min(10, height - 24))))
            }
        }
        .overlay(alignment: .leading) {
            item.barColor.frame(width: 4)
        }
        .clipShape(.rect(cornerRadius: corner))
        // The whole note, which the item may cut or have no room for.
        .help(Text(verbatim: note ?? ""))
        .accessibilityElement(children: .ignore)
        // A meeting with a step is one Return acts on, so it reads as a button, as a planned block does,
        // and only a button reports that the arrow keys chose it.
        .accessibilityAddTraits(adding == nil ? [] : .isButton)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(spokenLabel(note: note, isLogged: log?.isLogged == true))
        .accessibilityActions {
            if let attendance {
                attendance.actions
            }
            if let meetingLogs = MeetingLogs(item, review: dayReview) {
                meetingLogs.actions
            }
            if let adding {
                adding.actions
            }
            if let log, let dayReview {
                dayReview.logButton(log)
            }
        }
        // It reads as a button, so VO-Space takes its step, as a click on the button does.
        .modifier(MeetingPress(press: adding?.press))
        // Done entries have no other menu: Edit, Split and Delete stay in the list.
        .logMenu(log, from: dayReview)
    }

    /// The title, what it is, then `inlineNote` when given, the status, and
    /// "logged" when `isLogged`. In a narrow lane the detail gives way first,
    /// then the status and "logged", and the title last.
    ///
    /// Each part brings its own 8 pt before it, so a part that is left out
    /// takes no room from the title.
    private func line(inlineNote: String?, isLogged: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            title
                // Too long for its lane, it wraps where two lines fit, but not in the running item, nor over a note.
                .lineLimit(elapsed == 0 && height >= Self.twoLines && item.note == nil ? 2 : 1)
                .layoutPriority(2)
            detail(inlineNote: inlineNote)
            Spacer(minLength: 0)
            end(isLogged: isLogged)
        }
    }

    /// A meeting with a button, tall enough for two lines: one line while
    /// the whole title fits beside the short button, else the title on a
    /// line of the lane's whole width and the button at the end of a second.
    private func meetingLines(_ adding: AddMeeting, isLogged: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            // Measured as the whole title and "Add", drawn as the one line.
            HStack(spacing: 8) {
                title
                adding.compact
            }
            .hidden()
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) {
                line(inlineNote: nil, isLogged: isLogged)
            }
            VStack(alignment: .trailing, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    title
                        .layoutPriority(1)
                    detail(inlineNote: nil)
                    Spacer(minLength: 0)
                }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    end(isLogged: isLogged, startsLine: true)
                }
            }
        }
    }

    private var title: some View {
        Text(verbatim: item.title)
            .fontWeight(item.isCounted ? .semibold : .medium)
            .foregroundStyle(item.isCounted ? Color.ink : Color.muted)
    }

    /// What the item is, after the title, and `inlineNote`, cut first. A
    /// meeting's source shows whole or not at all.
    @ViewBuilder
    private func detail(inlineNote: String?) -> some View {
        if item.isMeeting {
            // A meeting's source is a short label, so it shows whole or not at all. One
            // that is not counted keeps "not counted", so the hatching never speaks alone.
            ViewThatFits(in: .horizontal) {
                item.timelineDetail?
                    .foregroundStyle(Color.muted)
                    .padding(.leading, 8)
                if !item.isCounted {
                    Text("not counted")
                        .foregroundStyle(Color.muted)
                        .padding(.leading, 8)
                }
                Color.clear.frame(width: 0, height: 0)
            }
        } else {
            withNote(item.timelineDetail, inlineNote)?
                .foregroundStyle(Color.muted)
                .padding(.leading, 8)
        }
    }

    /// The status, a meeting's button, and "logged" when `isLogged`. On a
    /// line it starts, the button has no gap before it.
    @ViewBuilder
    private func end(isLogged: Bool, startsLine: Bool = false) -> some View {
        if let adding {
            // "not tracked" goes whole before the title is cut, then the button
            // shortens to "Add", then to its icon, and it never goes.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    status?
                        .foregroundStyle(Color.muted)
                    adding
                }
                adding
                adding.compact
                adding.icon
            }
            .padding(.leading, startsLine ? 0 : 8)
            .layoutPriority(1)
        } else if case .runningBlock = item.kind {
            // The running block's state and time left are long, so they shorten with "…", and go only
            // in a lane that has no room for two letters before it.
            ViewThatFits(in: .horizontal) {
                runningStatus
                runningStatus
                    .frame(minWidth: 0, idealWidth: Self.leastStatus, maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 0, height: 0)
            }
            .layoutPriority(1)
        } else {
            // An entry's kind, and "not tracked" without the window's meeting steps, go whole or not at all.
            ViewThatFits(in: .horizontal) {
                status?
                    .foregroundStyle(Color.muted)
                    .padding(.leading, 8)
                Color.clear.frame(width: 0, height: 0)
            }
            .layoutPriority(1)
        }
        if isLogged {
            // VoiceOver says ", logged" either way, and an item too short for its line has none.
            LoggedMark.onTimeline
                .layoutPriority(1)
        }
    }

    /// The running block's status with the gap before it.
    private var runningStatus: some View {
        status?
            .foregroundStyle(Color.muted)
            .padding(.leading, 8)
    }

    /// What VoiceOver reads: the item, ", not tracked" for a meeting that can
    /// be added, ", logged" when `isLogged`, and the whole `note` at the end.
    private func spokenLabel(note: String?, isLogged: Bool) -> Text {
        var label = item.spokenStatusLabel
        if isLogged {
            label = Text("\(label), logged")
        }
        return note.map { Text("\(label), \($0)") } ?? label
    }
}

/// A timeline item's `detail`, such as its issue, then `note` after a dot,
/// or either alone, or `nil` for neither.
func withNote(_ detail: Text?, _ note: String?) -> Text? {
    switch (detail, note) {
    case let (detail?, note?): Text("\(detail) · \(note)")
    case let (detail?, nil): detail
    case let (nil, note?): Text(verbatim: note)
    case (nil, nil): nil
    }
}

private extension DayTimeline.Item {
    /// The note the timeline shows: an entry's, or the running block's, as
    /// one line, or `nil` for none. A meeting has none, and neither has a
    /// meeting entry, whose note is the meeting's title, which the meeting
    /// beside it shows.
    var note: String? {
        switch kind {
        case .meeting: nil
        case let .runningBlock(block, _): block.note.shownNote
        case let .entry(entry): entry.entry.kind == .meeting ? nil : entry.entry.note.shownNote
        }
    }
}
