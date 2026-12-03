import Foundation

// A session's agent tells the app which issue it works on with the hook
// tool's `issue` command. Any local process can run that command, so a report
// is only ever a label on a session: it starts nothing, sends nothing to a
// tracker and opens no address.

/// Why an issue report was refused.
public enum IssueReportError: Error, Equatable, Sendable {
    /// The key is empty, longer than ``IssueReport/maximumKeyLength``, or
    /// holds a character other than an ASCII letter, a digit or one of `-_#./`.
    case key
    /// The title is longer than ``IssueReport/maximumTitleLength`` once
    /// trimmed, or holds a control character, a line or paragraph separator,
    /// or an invisible format character other than the two joiners.
    case title
    /// The address is not an `https` address with a host and without a user
    /// name, or is longer than ``IssueReport/maximumAddressLength``.
    case address
}

/// An issue as a session's agent reports it from outside the app, checked
/// before it is trusted.
///
/// The hook tool checks it before it sends the report, and the app checks it
/// again when it decodes the report, so both refuse the same.
public struct IssueReport: Codable, Equatable, Sendable {
    /// The longest key, in characters.
    public static let maximumKeyLength = 40
    /// The longest title once trimmed, in Unicode scalars, so a title of
    /// combining marks counts every mark.
    public static let maximumTitleLength = 255
    /// The longest address, in bytes of UTF-8.
    public static let maximumAddressLength = 2048
    private static let keyPunctuation: Set<Character> = ["-", "_", "#", ".", "/"]

    /// The issue's key in its tracker, such as `ACM-412`.
    public let key: String
    /// The issue's title as the agent gave it, trimmed, or `nil` for none.
    /// Plain text, never markup.
    public let title: String?
    /// The issue's `https` address as the agent gave it, or `nil` for none.
    public let address: URL?

    enum CodingKeys: String, CodingKey {
        case key, title
        case address = "url"
    }

    /// The issue `key`, with `title` and `address` when the agent gave them.
    ///
    /// Throws the ``IssueReportError`` of the first part that is refused, in
    /// the order key, title, address. An empty title counts as none.
    public init(key: String, title: String? = nil, address: String? = nil) throws(IssueReportError) {
        guard key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) || Self.keyPunctuation.contains($0) }),
              (1 ... Self.maximumKeyLength).contains(key.count)
        else { throw .key }
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let title {
            guard title.unicodeScalars.count <= Self.maximumTitleLength,
                  !title.unicodeScalars.contains(where: Self.isControl)
            else { throw .title }
        }
        self.key = key
        self.title = title?.isEmpty == false ? title : nil
        self.address = try address.map(Self.checkedAddress)
    }

    /// The report in `decoder`, checked as ``init(key:title:address:)``
    /// checks it, so a report the app receives is refused as the tool refuses it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            key: container.decode(String.self, forKey: .key),
            title: container.decodeIfPresent(String.self, forKey: .title),
            address: container.decodeIfPresent(String.self, forKey: .address),
        )
    }

    /// Writes the report as ``init(from:)`` reads it, with the address as text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(address?.absoluteString, forKey: .address)
    }

    /// Whether `scalar` breaks a title's line or cannot be seen: a control
    /// character, a line or paragraph separator, or a format character, such
    /// as a zero-width space, a soft hyphen, a direction mark or a tag, which
    /// can make a title look empty, hide text or read in another order. The
    /// two joiners stay, because emoji and some scripts need them. The whole
    /// tag block is refused, its unassigned scalars too.
    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        case .format: scalar != "\u{200C}" && scalar != "\u{200D}"
        default: (0xE0000 ... 0xE007F).contains(scalar.value)
        }
    }

    private static func checkedAddress(_ text: String) throws(IssueReportError) -> URL {
        // A user name before the host can make an address read as another host's.
        guard text.utf8.count <= maximumAddressLength,
              let address = URL(string: text, encodingInvalidCharacters: false),
              address.scheme?.lowercased() == "https", address.host()?.isEmpty == false,
              address.user() == nil, address.password() == nil
        else { throw .address }
        return address
    }
}
