import Foundation
import Security
import Synchronization

/// Why a secret could not be read, saved or removed.
public enum SecretStoreError: Error, Equatable, Sendable {
    /// The Keychain refused, with this status code.
    case keychain(OSStatus)
}

/// Keeps secrets, such as a tracker's token, each under a reference that is
/// not itself secret, such as ``SchemaV3/TrackerAccount/keychainItemID``.
public protocol SecretStoring: Sendable {
    /// The secret kept under `reference`, or `nil` when there is none.
    func secret(for reference: String) throws -> String?

    /// Keeps `secret` under `reference`, in place of any secret kept there.
    func save(_ secret: String, for reference: String) throws

    /// Removes the secret kept under `reference`. Removing one that is not
    /// there does nothing.
    func removeSecret(for reference: String) throws
}

public extension SecretStoring {
    /// The secret kept under `reference`, read off the main actor, so a
    /// Keychain prompt never freezes the interface.
    @concurrent
    func secretOffMainActor(for reference: String) async throws -> String? {
        try secret(for: reference)
    }

    /// Keeps `secret` under `reference`, off the main actor.
    @concurrent
    func saveOffMainActor(_ secret: String, for reference: String) async throws {
        try save(secret, for: reference)
    }

    /// Removes the secret kept under `reference`, off the main actor.
    @concurrent
    func removeSecretOffMainActor(for reference: String) async throws {
        try removeSecret(for: reference)
    }
}

/// The secrets in the Keychain, as generic passwords of one service.
///
/// The items are in the login keychain, not the data protection keychain,
/// because that one needs an app signed with a team, which a clone may not have.
public struct KeychainSecrets: SecretStoring {
    /// The Keychain service the items belong to, derived from the bundle
    /// identifier by the caller.
    public let service: String

    /// The secrets of `service`.
    public init(service: String) {
        self.service = service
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
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    /// Removes the secret kept under `reference`, if there is one.
    public func removeSecret(for reference: String) throws {
        let status = SecItemDelete(query(for: reference) as CFDictionary)
        guard status != errSecItemNotFound else { return }
        try check(status)
    }

    private func query(for reference: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference,
        ]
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
