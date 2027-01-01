/// Where the app keeps its secrets: in the data protection keychain when its
/// signature allows that, otherwise in the login keychain.
public struct AppSecrets: Sendable {
    /// The secrets.
    public let store: any SecretStoring
    /// Whether macOS may ask for the login password before the app reads a
    /// secret, as it does after every update of an app signed for one Mac only.
    public let asksForPassword: Bool

    /// The secrets of `service` in this Mac's Keychain.
    public init(service: String) {
        self.init(
            protected: KeychainSecrets(service: service, isProtected: true),
            login: KeychainSecrets(service: service),
            canProtect: KeychainSecrets.canProtect(service: service),
        )
    }

    /// The secrets in `protected` when the app `canProtect` them there, which
    /// takes over what `login` still holds. A read never asks, so none is
    /// kept in memory. Otherwise those in `login`, each read once.
    init(protected: any SecretStoring, login: any SecretStoring, canProtect: Bool) {
        store = canProtect ? MovingSecrets(from: login, to: protected) : RememberedSecrets(login)
        asksForPassword = !canProtect
    }
}

/// The secrets of one store, which takes over those an older one still
/// holds, each when it is first asked for.
///
/// A secret that only the older store has is written to the new one, read
/// back from there, and only then removed from the older one. A move that
/// stops halfway loses nothing, and the next read tries it again.
public struct MovingSecrets: SecretStoring {
    private let older: any SecretStoring
    private let current: any SecretStoring

    /// The secrets of `current`, with those of `older` moved there one by one.
    public init(from older: any SecretStoring, to current: any SecretStoring) {
        self.older = older
        self.current = current
    }

    /// The secret kept under `reference`, moved first when only the older
    /// store has it, or `nil` when neither has.
    public func secret(for reference: String) throws -> String? {
        if let secret = try current.secret(for: reference) {
            return secret
        }
        guard let secret = try older.secret(for: reference) else { return nil }
        // It is good wherever it lies, so a move that fails here only waits for the next read.
        try? current.save(secret, for: reference)
        if (try? current.secret(for: reference)) == secret {
            try? older.removeSecret(for: reference)
        }
        return secret
    }

    /// Keeps `secret` under `reference` in the new store, and drops one the older store still holds.
    public func save(_ secret: String, for reference: String) throws {
        try current.save(secret, for: reference)
        // Left behind when this fails, but never read again: the new store is asked first.
        try? older.removeSecret(for: reference)
    }

    /// Removes the secret kept under `reference` from both stores, from each
    /// also when the other refuses. So it can be gone although this throws:
    /// the older store had it alone, and the new one refused. He asked for
    /// the removal, and another try ends it.
    public func removeSecret(for reference: String) throws {
        let removal = Result { try older.removeSecret(for: reference) }
        try current.removeSecret(for: reference)
        try removal.get()
    }
}
