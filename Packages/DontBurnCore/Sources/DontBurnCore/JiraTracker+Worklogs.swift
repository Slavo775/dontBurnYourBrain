import Foundation

// Jira's worklogs, through REST API version 3:
// https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issue-worklogs/
// Each change keeps Jira's defaults, `adjustEstimate=auto` and
// `notifyUsers=true`, the same as logging time by hand in Jira.

public extension JiraTracker {
    /// Adds `draft` to the issue `issueKey` as a worklog: its seconds, its
    /// start in Jira's format and its time zone, and its comment as a
    /// paragraph per line, or none when it is empty.
    func addWorklog(_ draft: WorklogDraft, to issueKey: String) async throws -> Worklog {
        let body = JiraWorklogBody(
            timeSpentSeconds: draft.seconds, started: Self.jiraTime(draft.start, in: draft.timeZone),
            comment: draft.comment.isEmpty ? nil : JiraDocument(draft.comment),
        )
        let made: JiraWorklog = try await answer(worklogPath(issueKey), method: "POST", body: body.encoded())
        return try worklog(from: made)
    }

    /// Changes the worklog `id` to `seconds` and `comment`, an empty one
    /// clearing Jira's. Its start stays.
    func updateWorklog(_ id: String, on issueKey: String, seconds: Int, comment: String) async throws -> Worklog {
        let body = JiraWorklogBody(timeSpentSeconds: seconds, started: nil, comment: JiraDocument(comment))
        let changed: JiraWorklog = try await answer(worklogPath(issueKey, id: id), method: "PUT", body: body.encoded())
        return try worklog(from: changed)
    }

    /// Removes the worklog `id`.
    func removeWorklog(_ id: String, from issueKey: String) async throws {
        _ = try await data(worklogPath(issueKey, id: id), method: "DELETE")
    }

    /// The worklog `id`, or `nil` when Jira answers 404: it is gone, or the
    /// account can no longer see it.
    func worklog(_ id: String, on issueKey: String) async throws -> Worklog? {
        do {
            let found: JiraWorklog = try await answer(worklogPath(issueKey, id: id))
            return try worklog(from: found)
        } catch IssueTrackerError.notFound {
            return nil
        }
    }

    /// The signed-in account's worklog on `issueKey` with `draft`'s seconds
    /// that started within a minute of `draft`'s start, or `nil` for none.
    ///
    /// Asks Jira who is signed in, then lists the issue's worklogs that
    /// started within that minute. Nothing else is sent to Jira to tell a
    /// worklog apart, so it names nothing the sheet did not show.
    func worklog(matching draft: WorklogDraft, on issueKey: String, besides ids: Set<String>) async throws -> Worklog? {
        let path = try worklogPath(issueKey)
        let user: JiraUser = try await answer("/rest/api/3/myself")
        let started = Int((draft.start.timeIntervalSince1970 * 1000).rounded())
        let page: JiraWorklogPage
        do {
            page = try await answer(path, [
                URLQueryItem(name: "startedAfter", value: String(started - 60000)),
                URLQueryItem(name: "startedBefore", value: String(started + 60000)),
                URLQueryItem(name: "maxResults", value: "100"),
            ])
        } catch IssueTrackerError.notFound {
            return nil
        }
        let formatter = Self.timeFormatter(draft.timeZone)
        let found = page.worklogs.first { worklog in
            guard !ids.contains(worklog.id), worklog.author?.accountId == user.accountId,
                  worklog.timeSpentSeconds == draft.seconds,
                  let start = worklog.started.flatMap(formatter.date(from:))
            else { return false }
            return abs(start.timeIntervalSince(draft.start)) < 60
        }
        return try found.map(worklog(from:))
    }
}

extension JiraTracker {
    /// `date` as Jira writes a worklog's start, such as
    /// `2026-12-02T16:00:00.000+0100`, in `timeZone`.
    static func jiraTime(_ date: Date, in timeZone: TimeZone) -> String {
        timeFormatter(timeZone).string(from: date)
    }

    /// Whether `text` is a worklog id: digits only, as Jira's are.
    static func isWorklogID(_ text: String) -> Bool {
        text.wholeMatch(of: /[0-9]{1,20}/) != nil
    }

    /// Whether a request that failed with `code` never reached the tracker:
    /// no network, no such host, no connection or no secure one. Any other
    /// failure, such as a timeout or a dropped connection, may come after the
    /// tracker took the request.
    static func sentNothing(_ code: URLError.Code) -> Bool {
        let beforeSending: Set<URLError.Code> = [
            .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
            .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
            .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection, .internationalRoamingOff,
            .dataNotAllowed,
        ]
        return beforeSending.contains(code)
    }

    private static func timeFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        return formatter
    }

    /// The path of the issue `issueKey`'s worklogs, or of its worklog `id`.
    /// The key goes in only after its shape check and the id only when it is
    /// digits, so each is one path segment.
    private func worklogPath(_ issueKey: String, id: String? = nil) throws -> String {
        guard let key = Self.issueKey(issueKey), id.map(Self.isWorklogID) != false else {
            throw IssueTrackerError.unexpectedResponse
        }
        return "/rest/api/3/issue/\(key)/worklog" + (id.map { "/\($0)" } ?? "")
    }

    private func worklog(from found: JiraWorklog) throws -> Worklog {
        guard Self.isWorklogID(found.id), found.timeSpentSeconds >= 0 else {
            throw IssueTrackerError.unexpectedResponse
        }
        let comment = found.comment?.plainText ?? ""
        guard comment.utf16.count <= TimeReview.commentLimit else { throw IssueTrackerError.unexpectedResponse }
        return Worklog(id: found.id, seconds: found.timeSpentSeconds, comment: comment)
    }
}

// The fields of Jira's worklogs that the app sends and reads. Every other field is left out.

private struct JiraWorklogBody: Encodable {
    let timeSpentSeconds: Int
    let started: String?
    let comment: JiraDocument?

    func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }
}

/// A comment in Atlassian Document Format: one paragraph per line.
private struct JiraDocument: Encodable {
    var type = "doc"
    var version = 1
    let content: [JiraNode]

    /// `text`, a paragraph per line. An empty one has no paragraph.
    init(_ text: String) {
        content = text.isEmpty ? [] : text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.isEmpty ? JiraNode(type: "paragraph") : JiraNode(
                type: "paragraph", content: [JiraNode(type: "text", text: String(line))],
            )
        }
    }
}

/// One node of a document in Atlassian Document Format.
private struct JiraNode: Codable {
    let type: String
    var text: String?
    var content: [JiraNode]?

    /// The node's text: a text node's own, a line break for a hard break,
    /// and for any other node its children's, a document's blocks one per line.
    var plainText: String {
        switch type {
        case "text": text ?? ""
        case "hardBreak": "\n"
        default: (content ?? []).map(\.plainText).joined(separator: type == "doc" ? "\n" : "")
        }
    }
}

private struct JiraWorklog: Decodable {
    struct Author: Decodable {
        let accountId: String
    }

    let id: String
    let timeSpentSeconds: Int
    let started: String?
    let author: Author?
    let comment: JiraNode?
}

private struct JiraWorklogPage: Decodable {
    let worklogs: [JiraWorklog]
}
