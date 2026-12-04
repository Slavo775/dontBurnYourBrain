import DontBurnCore
import SwiftUI

/// What the footer's button is doing.
enum ReviewWork {
    /// Asking the trackers what the sheet needs.
    case checking
    /// Sending what he confirmed.
    case sending
}

/// "Tracked h:mm, to send h:mm" under the last row: every row's tracked
/// time, and what the rows that are sent send. Beside it the button that
/// sends the day, with what it will do.
struct ReviewFooter: View {
    let review: TimeReview
    let work: ReviewWork?
    let send: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Color.line.frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    let tracked = MenuBarLabel.hoursAndMinutes(review.tracked)
                    let toSend = MenuBarLabel.hoursAndMinutes(review.toSend)
                    Text("Tracked \(tracked), to send \(toSend)")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .accessibilityLabel(Text(
                            "Tracked \(spokenTime(review.tracked)), to send \(spokenTime(review.toSend))",
                        ))
                    if let pending {
                        Text(pending)
                            .font(.callout)
                            .foregroundStyle(Color.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: send) {
                    Text(buttonTitle)
                }
                .buttonStyle(PanelButtonStyle(isProminent: true))
                .disabled(work != nil || pending == nil)
            }
        }
        .padding(.top, 26)
    }

    /// The rows that wait, by what sending does with them, such as "2 to add
    /// and 1 to update", or `nil` when none waits.
    private var pending: String? {
        let actions = review.rows.compactMap(\.pendingAction)
        let parts = [
            (WorklogAction.add, String(localized: "\(actions.count { $0 == .add }) to add")),
            (.update, String(localized: "\(actions.count { $0 == .update }) to update")),
            (.remove, String(localized: "\(actions.count { $0 == .remove }) to remove")),
        ]
        .filter { action, _ in actions.contains(action) }
        .map(\.1)
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and))
    }

    private var buttonTitle: String {
        switch work {
        case .checking: String(localized: "Checking the tracker…")
        case .sending: String(localized: "Sending…")
        case nil where pending != nil: String(localized: "Send to the tracker…")
        case nil where review.rows.contains(where: { $0.worklogState == .sent }):
            String(localized: "Everything is in the tracker")
        case nil: String(localized: "Nothing selected")
        }
    }
}

/// The sheet that names every step before anything goes out: what each does,
/// with its issue's key and hours, under its site's address, and where the
/// tracker holds other values than were sent, those too. His values win.
struct SendSheet: View {
    let steps: [WorklogStep]
    let cancel: () -> Void
    let send: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Send to the tracker?")
                .font(.title3.weight(.semibold))
            Text("Nothing goes out until you press Send. Worklogs are seen by everyone who sees the issue.")
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(sites, id: \.self) { site in
                        Text("To \(site)")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.muted)
                            .padding(.top, 6)
                        ForEach(steps.filter { $0.site == site }) { step in
                            StepLine(step: step)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 320)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Send", action: send)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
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

/// One step of the sheet, and what the tracker holds now when it differs.
private struct StepLine: View {
    let step: WorklogStep

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            let key = step.issueKey
            let time = MenuBarLabel.hoursAndMinutes(TimeInterval(step.seconds))
            switch step.action {
            case .add: Text("Add \(key), \(time)")
            case .update: Text("Update \(key) to \(time)")
            case .remove: Text("Remove \(key), \(time)")
            }
            if let has = step.trackerHas {
                let hours = MenuBarLabel.hoursAndMinutes(TimeInterval(has.seconds))
                Group {
                    if step.action == .remove {
                        Text("Changed in the tracker since it was sent: it has \(hours) now.")
                    } else {
                        Text("Changed in the tracker since it was sent: it has \(hours) now. Yours replaces it.")
                    }
                }
                .font(.callout)
                .foregroundStyle(Color.warn)
            }
        }
        .monospacedDigit()
    }
}
