import Foundation

// What he types over a row's number and comment for the tracker.

public extension TimeReview {
    /// The time `text` names as `h:mm` or as whole hours, such as `3:15` or
    /// `2`, or `nil` when it names none or more than ``maximumTime``.
    static func time(typed text: String) -> TimeInterval? {
        guard let match = text.trimmingCharacters(in: .whitespaces).wholeMatch(of: /([0-9]{1,2})(?::([0-5][0-9]))?/),
              let hours = Int(match.1)
        else { return nil }
        let time = TimeInterval((hours * 60 + (match.2.flatMap { Int($0) } ?? 0)) * 60)
        return time <= maximumTime ? time : nil
    }

    /// The time `text`, typed over the `shown` one, changes it to, or `nil`
    /// when it changes nothing: it names no time, see ``time(typed:)``, or
    /// the whole minutes `shown` holds, however it is written, such as `2`
    /// over 2:00. So the shown number never becomes his own by itself.
    static func change(typed text: String, over shown: TimeInterval) -> TimeInterval? {
        guard let time = time(typed: text), time != held(shown) else { return nil }
        return time
    }
}

extension TimeReview {
    /// `time` in whole minutes, from 0:00 to ``maximumTime``.
    static func held(_ time: TimeInterval) -> TimeInterval {
        (min(max(0, time), maximumTime) / 60).rounded(.down) * 60
    }

    /// The comment `text`, typed over the notes a row `offered`, keeps as
    /// his own: `text` cut to `limit`, or none, an empty text, when
    /// that is `offered`. So the offered notes never become his own by
    /// themselves, as when the field writes its text back with no key
    /// pressed, and the row keeps following its entries' notes.
    static func comment(typed text: String, over offered: String, limit: Int = commentLimit) -> String {
        let comment = capped(text, to: limit)
        return comment == offered ? "" : comment
    }
}
