import DontBurnCore
import SwiftData
import SwiftUI

/// What the footer's button is doing: what the store's sender does.
typealias ReviewWork = WorklogSender.Work

/// The prototype's review footer: "Tracked h:mm, going to the tracker h:mm" under the
/// last row, with where the day stands in its trackers below it, and beside
/// them the button that sends the day, named after what it will do, such as
/// "Send 2 worklogs (5:00)" or "Send 1 and update 1". It counts only what
/// waits for him, not what goes by itself or what the Tasks app sends. Beside
/// narrow rows, the button goes under the totals, at the rows' end.
struct ReviewFooter: View {
    let review: TimeReview
    let work: ReviewWork?
    var isNarrow = false
    let send: () -> Void

    var body: some View {
        // A line, then 18 pt down to the totals and the button, centred on each other.
        VStack(alignment: .leading, spacing: 18) {
            Color.line.frame(height: 1)
            let layout = isNarrow
                ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    let tracked = MenuBarLabel.hoursAndMinutes(review.tracked)
                    let toSend = MenuBarLabel.hoursAndMinutes(review.toSend)
                    // The prototype's sum of the "Goes to the tracker" column,
                    // which also counts what is in the tracker already.
                    let spoken = spokenTime(review.tracked)
                    Group {
                        if forwards?.isAll == true {
                            Text("Tracked \(tracked)")
                                .accessibilityLabel(Text("Tracked \(spoken)"))
                        } else {
                            Text("Tracked \(tracked), going to the tracker \(toSend)")
                                .accessibilityLabel(Text(
                                    "Tracked \(spoken), going to the tracker \(spokenTime(review.toSend))",
                                ))
                        }
                    }
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    if let status {
                        Text(status)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let forwards, forwards.sends || forwards.waits {
                        OpenTimesheetButton()
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: send) {
                    Text(buttonTitle)
                        .monospacedDigit()
                }
                .buttonStyle(PanelButtonStyle(isProminent: true, isLarge: true))
                .disabled(work != nil || waiting == nil)
                .accessibilityLabel(Text(work == nil ? waiting?.spoken ?? buttonTitle : buttonTitle))
            }
        }
        .padding(.top, 26)
    }

    /// What the Tasks app's sending leaves of the day's rows, or `nil` for none.
    private var forwards: TimeReview.Forwards? {
        review.forwards
    }

    /// What sending does now, or `nil` when no row waits.
    private var waiting: (shown: String, spoken: String)? {
        let steps = review.rows.filter { !$0.isLeftToApp }.flatMap(\.pendingSteps)
        let adds = steps.filter { $0.action == .add }
        let addTime = TimeInterval(adds.reduce(0) { $0 + $1.seconds })
        let updates = steps.count { $0.action == .update }
        let removals = steps.count { $0.action == .remove }
        let title = switch (adds.count, updates, removals) {
        case (0, 0, 0): nil as String?
        case let (add, 0, 0):
            String(localized: "Send \(add) worklogs (\(MenuBarLabel.hoursAndMinutes(addTime)))")
        case let (0, update, 0): String(localized: "Update \(update) worklogs in the tracker")
        case let (0, 0, removal): String(localized: "Remove \(removal) worklogs from the tracker")
        case let (add, update, 0): String(localized: "Send \(add) and update \(update)")
        case let (add, 0, removal): String(localized: "Send \(add) and remove \(removal)")
        case let (0, update, removal): String(localized: "Update \(update) and remove \(removal)")
        case let (add, update, removal): String(localized: "Send \(add), update \(update) and remove \(removal)")
        }
        guard let title else { return nil }
        // VoiceOver reads "5:00" as a time of day, so the add alone speaks its hours.
        let spoken = updates == 0 && removals == 0
            ? String(localized: "Send \(adds.count) worklogs, \(spokenTime(addTime))")
            : title
        return (title, spoken)
    }

    private var buttonTitle: String {
        switch work {
        case .checking: String(localized: "Checking the tracker…")
        case .sending: String(localized: "Sending…")
        // What goes by itself takes a moment and asks nothing of him, and a move has a sheet of its own.
        case .writing, .moving, nil:
            if let waiting {
                waiting.shown
            } else if review.rows.contains(where: { $0.isLeftToApp && $0.pendingAction != nil }) {
                String(localized: "Goes by itself")
            } else if let forwards {
                forwards.buttonTitle
            } else if review.rows.contains(where: { $0.worklogState == .sent }) {
                String(localized: "Everything is in the tracker")
            } else {
                String(localized: "Nothing selected")
            }
        }
    }

    /// Where the day stands in its trackers, under the totals: the rows that
    /// go from here, then those that the Tasks app sends, or `nil` for nothing to say.
    private var status: String? {
        let sentences = [ownStatus].compactMap(\.self) + (forwards?.sentences ?? [])
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// Where the rows that go from here stand, or `nil` without any, and
    /// while a failure leaves it open.
    private var ownStatus: String? {
        guard forwards?.isAll != true else { return nil }
        let rows = review.rows.filter { $0.issue != nil && $0.forward == nil }
        if !rows.isEmpty, rows.allSatisfy({ $0.goesByItself && !$0.waitsForHim }) {
            return String(localized: "This time goes by itself. Change a number or untick a row, and that goes too.")
        }
        var isOpen = false
        for row in rows {
            switch row.worklogState {
            case .sent, .changed, .toRemove:
                return String(localized: "Sent. Change a number or untick a row, then send again.")
            // A failed row may have gone out before, and a gone account's did,
            // so neither says whether anything of the day is in a tracker.
            case .failed, .accountGone:
                isOpen = true
            case .noIssue, .leftOut, .nothingToSend, .otherAccount, .toSend, .forwarded:
                break
            }
        }
        return isOpen ? nil : String(localized: "Nothing has been sent yet.")
    }
}

extension WorklogFailure {
    /// What the row says about the failure: what went wrong, and what to do.
    var message: String {
        switch self {
        case .unknownIssue: String(localized: "The tracker doesn't know this issue, so it was not sent.")
        case .signInRefused: String(localized: "The tracker refused the sign-in. Check the account in Settings.")
        case .signInMissing:
            String(localized: "The account's sign-in is missing. Remove the account in Settings and add it again.")
        case .siteMismatch:
            String(localized: """
            The account's address isn't the one its sign-in was saved for, so nothing was sent. \
            Remove the account in Settings and add it again.
            """)
        case .keychainRefused:
            String(localized: "The Keychain did not give this account's sign-in. Send again to be asked again.")
        case .noPermission: String(localized: "The account may not log time on this issue.")
        case .unreachable: String(localized: "The tracker could not be reached. Nothing went out. Try again.")
        case .busy: String(localized: "The tracker asked to wait. Try again in a few minutes.")
        case .noAnswer:
            String(localized: "No answer came, so the tracker may have it. Trying again looks for it first.")
        case .unexpectedResponse: String(localized: "The tracker's answer could not be read. Try again later.")
        case .changedThere:
            String(localized: """
            The tracker has other time here now, or none, changed there since it was sent. \
            Nothing was written over it. Send puts yours in its place.
            """)
        case .appMissing: String(localized: "The Tasks app is not on this Mac. Nothing went out.")
        case .appTooOld:
            String(localized: "This version of the Tasks app is too old. Update it to 0.4.0 or newer, then try again.")
        case .appNeedsNode:
            String(localized: "The Tasks app needs Node.js, version 22.13 or newer. Nothing went out.")
        case .appDisconnected:
            String(localized: "This app is switched off in the Tasks app, so nothing went out. Switch it on there.")
        case .appHasOtherTasks:
            String(localized: """
            These are not the tasks this app was connected to, so nothing went out. \
            Connect again in Settings, Trackers.
            """)
        case .appIsBroken: String(localized: "The Tasks app can't read one of its files. Nothing went out.")
        case .refused: String(localized: "The tracker did not take this time, so it was not written.")
        }
    }
}

extension TimeReviewError {
    /// Why the row keeps its issue, and how to change it all the same.
    var message: String {
        switch self {
        case .inTracker:
            // Unticking and sending removes the worklog, then the issue can change.
            String(
                localized: "This time is in the tracker. Untick the row and send to remove it, then change the issue.",
            )
        case .thereFromElsewhere:
            String(localized: """
            The tracker has this time from elsewhere, such as a file, and the app leaves it as it is. Remove it \
            there, then change the entry's issue in History.
            """)
        }
    }
}

/// The sheet that names every step before anything goes out: under its
/// site's address, or that it stays on this Mac, what each does with its issue's key and hours, and his
/// comment. Where the tracker holds other values than were sent, those
/// too, beside his. His values win. It follows the hook's install sheet.
struct SendSheet: View {
    let steps: [WorklogStep]
    let cancel: () -> Void
    let send: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Send to the tracker?")
                .font(.headline)
            note
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(sites, id: \.self) { site in
                        heading(site)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.muted)
                            .padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                        // The steps of a site in one box, as the prototype groups a list.
                        VStack(alignment: .leading, spacing: 0) {
                            let siteSteps = steps.filter { $0.site == site }
                            ForEach(siteSteps) { step in
                                if step.id != siteSteps.first?.id {
                                    Color.line.frame(height: 1)
                                }
                                StepLine(step: step)
                            }
                        }
                        .background(Color.sunken, in: .rect(cornerRadius: 8))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // As tall as the steps, up to where the list scrolls.
            .frame(maxHeight: 320)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Send", action: send)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 460)
    }

    /// That nothing goes out by itself, and who sees it once it did.
    private var note: Text {
        steps.contains(where: \.trackerKind.isShared)
            ? Text("Nothing goes out until you press Send. Worklogs are seen by everyone who sees the issue.")
            : Text("Nothing goes out until you press Send.")
    }

    /// Where the steps of `site` go: its address, or for a tracker that
    /// nobody else sees, which one it is.
    private func heading(_ site: String) -> Text {
        guard let kind = steps.first(where: { $0.site == site })?.trackerKind, !kind.isShared else {
            return Text("To \(site)")
        }
        return Text("To the \(kind.name) on this Mac")
    }

    /// The sites the steps go to, in the order of their first step.
    private var sites: [String] {
        steps.map(\.site).reduce(into: []) { sites, site in
            if !sites.contains(site) {
                sites.append(site)
            }
        }
    }
}

/// One step of the sheet: what it does with the issue's key on the left and
/// its hours on the right, then that it is agents' time, for a tracker that
/// keeps it apart, the comment it sends, and what the tracker holds now when
/// that differs from what was sent.
private struct StepLine: View {
    let step: WorklogStep

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                let key = Text(verbatim: step.issueKey).fontWeight(.semibold)
                Group {
                    switch step.action {
                    case .add: Text("Add \(key)")
                    case .update: Text("Update \(key)")
                    case .remove: Text("Remove \(key)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: MenuBarLabel.hoursAndMinutes(TimeInterval(step.seconds)))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .accessibilityLabel(Text(verbatim: spokenTime(TimeInterval(step.seconds))))
            }
            if step.isAgents {
                Text("Agents' time")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
            }
            // What goes out with it. A removal sends nothing.
            if step.action != .remove, !step.comment.isEmpty {
                Text(verbatim: step.comment)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(2)
            }
            if let has = step.trackerHas {
                trackerHas(has)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.warn)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    /// What the tracker holds now, and for a change, that his values replace it.
    private func trackerHas(_ has: Worklog) -> Text {
        let hours = MenuBarLabel.hoursAndMinutes(TimeInterval(has.seconds))
        let comment = has.comment
        return switch (step.action == .remove, comment.isEmpty) {
        case (true, true): Text("The tracker has \(hours) now, changed there since it was sent.")
        case (true, false): Text("The tracker has \(hours) and “\(comment)” now, changed there since it was sent.")
        case (false, true): Text("The tracker has \(hours) now, changed there since it was sent. Yours replaces it.")
        case (false, false):
            Text("The tracker has \(hours) and “\(comment)” now, changed there since it was sent. Yours replaces it.")
        }
    }
}

#if DEBUG
// The sample review day with ACM-415 left out after it was sent, and
// ACM-398 changed in the tracker since: an update with the tracker's values
// in amber, two adds and a removal, as the sender works them out.
#Preview("Send sheet") {
    @Previewable @State var container = ModelContainer.sample
    @Previewable @State var steps: [WorklogStep] = []
    SendSheet(steps: steps, cancel: {}, send: {})
        .task {
            let now = Date(timeIntervalSince1970: 1_768_466_490)
            let calendar = Calendar.current
            guard let context = container?.mainContext,
                  let day = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now))
            else { return }
            let review = { try TimeReview(day: day, in: context, now: now, calendar: calendar) { _ in true } }
            let edited = Worklog(id: "20002", seconds: 3000, comment: "Edited in the tracker")
            let tracker = SampleIssueTracker(
                others: SampleData.otherIssues, worklogs: SampleData.sentWorklogs.merging(["ACM-398": [edited]]) { $1 },
            )
            let sender = WorklogSender(context: context, timeZone: calendar.timeZone) { _ in tracker }
            // A preview has nobody to tell, so a failure only leaves the sheet without steps.
            try? review().rows.first { $0.issue?.key == "ACM-415" }?.keep(isLeftOut: true, in: context)
            steps = await (try? sender.prepare(review())) ?? []
        }
}
#endif
