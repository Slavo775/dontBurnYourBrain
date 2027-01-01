import CryptoKit
import Foundation

/// What a settings file held before the hook was installed, as far as an
/// uninstall compares it: a digest of the whole file, a digest of each
/// top-level value, and the text of `hooks` alone.
///
/// A settings file can hold tokens in `env`, so no other value is kept. A
/// digest tells whether a value changed and nothing else about it.
public struct HookOriginal: Codable, Equatable, Sendable {
    /// One top-level key with the digest of its value.
    struct Key: Codable, Equatable {
        let name: String
        let digest: String
    }

    /// The SHA-256 of the file's bytes, in hexadecimal.
    let digest: String
    /// The top-level keys in the order of the file, or `nil` when it was no JSON object.
    let keys: [Key]?
    /// The value of `hooks` as text, or `nil` when the file had none.
    let hooks: String?

    /// What `data`, a settings file's bytes, holds. Zero bytes count as an empty object.
    init(_ data: Data) {
        digest = Self.digest(of: data)
        // Text that cannot be read has no keys to compare.
        let members = data.isEmpty ? [] : (try? JSONValue(parsing: data))?.members
        keys = members?.map { Key(name: $0.key, digest: Self.digest(of: Data($0.value.formatted.utf8))) }
        hooks = members?["hooks"]?.formatted
    }

    /// Whether `data` is byte for byte what the file held.
    func isIdentical(to data: Data) -> Bool {
        digest == Self.digest(of: data)
    }

    /// The top-level keys whose value in the settings `data` differs from
    /// what it was, in the order of `data` and then of the file before, or
    /// `nil` when either was no JSON object. A value that only stands in
    /// another order of keys or another formatting of the file is the same.
    func differingKeys(in data: Data) -> [String]? {
        guard let before = keys, let now = HookOriginal(data).keys else { return nil }
        func value(of name: String, in keys: [Key]) -> String? {
            keys.first { $0.name.utf8.elementsEqual(name.utf8) }?.digest
        }
        let names = now.map(\.name) + before.map(\.name).filter { value(of: $0, in: now) == nil }
        return names.filter { value(of: $0, in: now) != value(of: $0, in: before) }
    }

    private static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { byte in
            let text = String(byte, radix: 16)
            return byte < 16 ? "0" + text : text
        }.joined()
    }
}
