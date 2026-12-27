import Foundation
import Security
import Synchronization

/// Why a secret could not be read, saved or removed.
public enum SecretStoreError: Error, Equatable, Sendable {
    /// The Keychain refused, with this status code.
    case keychain(OSStatus)
}

/// Keeps secrets, such as a tracker's token, each under a reference that is
/// not itself secret, such as ``SchemaV16/TrackerAccount/keychainItemID``.
public protocol SecretStoring: Sendable {
    /// The secret kept under `reference`, or `nil` when there is none.
    func secret(for reference: String) throws -> String?

    /// Keeps `secret` under `reference`, in place of any secret kept there.
    func save(_ secret: String, for reference: String) throws

    /// Removes the secret kept under `reference`. Removing one that is not
    /// there does nothing.
    func removeSecret(for reference: String) throws
}

/// The secrets in the Keychain, as generic passwords of one service.
///
/// macOS has two keychains. An item in the login keychain trusts the copy of
/// the app that wrote it, so one signed for this Mac only asks for the login
/// password after every update. An item in the data protection keychain
/// belongs to the app whatever its version, is readable only on this Mac
/// while it is unlocked, and never asks. That one needs a signature that
/// names a keychain group, which a clone without a team cannot have, see
/// ``canProtect(service:)``.
public struct KeychainSecrets: SecretStoring {
    /// The Keychain service the items belong to, derived from the bundle
    /// identifier by the caller.
    public let service: String
    /// Whether the items are in the data protection keychain, not the login keychain.
    public let isProtected: Bool

    /// The secrets of `service`, in the data protection keychain when `isProtected`.
    public init(service: String, isProtected: Bool = false) {
        self.service = service
        self.isProtected = isProtected
    }

    /// Whether this app may use the data protection keychain for `service`.
    ///
    /// Asks for an item that never exists, so nothing is read and nothing
    /// prompts. Only the answer that the signature lacks the keychain group
    /// says no. Any other, also a failure, comes from a keychain the app may use.
    public static func canProtect(service: String) -> Bool {
        let query = KeychainSecrets(service: service, isProtected: true).query(for: "none")
        return SecItemCopyMatching(query as CFDictionary, nil) != errSecMissingEntitlement
    }

    /// The secret kept under `reference`, or `nil` when there is none.
    public func secret(for reference: String) throws -> String? {
        var query = query(for: reference)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status != errSecItemNotFound else { return nil }
        try check(status)
        guard let data = result as? Data, let secret = String(bytes: data, encoding: .utf8) else {
            throw SecretStoreError.keychain(errSecDecode)
        }
        return secret
    }

    /// Keeps `secret` under `reference`, in place of any secret kept there.
    public func save(_ secret: String, for reference: String) throws {
        let data = Data(secret.utf8)
        let status = SecItemUpdate(
            query(for: reference) as CFDictionary, [kSecValueData as String: data] as CFDictionary,
        )
        guard status == errSecItemNotFound else {
            try check(status)
            return
        }
        var item = query(for: reference)
        item[kSecValueData as String] = data
        if isProtected {
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    /// Removes the secret kept under `reference`, if there is one.
    public func removeSecret(for reference: String) throws {
        let status = SecItemDelete(query(for: reference) as CFDictionary)
        guard status != errSecItemNotFound else { return }
        try check(status)
    }

    private func query(for reference: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference,
        ]
        // Without it the login keychain is meant.
        if isProtected {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    private func check(_ status: OSStatus) throws(SecretStoreError) {
        guard status == errSecSuccess else { throw .keychain(status) }
    }
}

/// Secrets kept in memory only, for tests, previews and the sample data.
public final class InMemorySecrets: SecretStoring {
    private let secrets = Mutex<[String: String]>([:])

    /// An empty store.
    public init() {}

    /// The secret kept under `reference`, or `nil` when there is none.
    public func secret(for reference: String) -> String? {
        secrets.withLock { $0[reference] }
    }

    /// Keeps `secret` under `reference`, in place of any secret kept there.
    public func save(_ secret: String, for reference: String) {
        secrets.withLock { $0[reference] = secret }
    }

    /// Removes the secret kept under `reference`, if there is one.
    public func removeSecret(for reference: String) {
        secrets.withLock { $0[reference] = nil }
    }
}

/// The secrets of another store, each kept in memory once it was read, for
/// as long as this store lives.
///
/// A Keychain read may ask the user for the login password each time, as it
/// does after every update of an app signed for one Mac only, so a secret
/// that was read is read once. A read that failed or found nothing is not
/// kept, so the next read asks the other store again. Saving keeps the new
/// secret, and removing drops it.
public final class RememberedSecrets: SecretStoring {
    private let base: any SecretStoring
    private let read = Mutex<[String: String]>([:])

    /// The secrets of `base`, none of them read yet.
    public init(_ base: any SecretStoring) {
        self.base = base
    }

    /// The secret kept under `reference`: the one read before, or else read
    /// from the other store now, or `nil` when there is none.
    public func secret(for reference: String) throws -> String? {
        if let secret = read.withLock({ $0[reference] }) {
            return secret
        }
        let secret = try base.secret(for: reference)
        read.withLock { $0[reference] = secret }
        return secret
    }

    /// Keeps `secret` under `reference` in the other store, then in memory.
    public func save(_ secret: String, for reference: String) throws {
        try base.save(secret, for: reference)
        read.withLock { $0[reference] = secret }
    }

    /// Forgets the secret under `reference`, then removes it from the other store.
    public func removeSecret(for reference: String) throws {
        read.withLock { $0[reference] = nil }
        try base.removeSecret(for: reference)
    }
}
