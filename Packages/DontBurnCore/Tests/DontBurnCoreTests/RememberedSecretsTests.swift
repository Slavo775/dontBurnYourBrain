@testable import DontBurnCore
import Foundation
import Synchronization
import Testing

// The store that reads each secret of another store once. The references
// and tokens are made up.

/// A store that keeps every read it was asked for, and can refuse a reference.
private final class CountingSecrets: SecretStoring {
    private struct State {
        var stored: [String: String] = [:]
        var reads: [String] = []
        var refused: Set<String> = []
    }

    private let state = Mutex(State())

    /// The references read, in order.
    var reads: [String] {
        state.withLock { $0.reads }
    }

    /// What the store itself holds under `reference`, without counting a read.
    func stored(_ reference: String) -> String? {
        state.withLock { $0.stored[reference] }
    }

    /// Changes what the store holds under `reference`, as another app could.
    func put(_ secret: String?, for reference: String) {
        state.withLock { $0.stored[reference] = secret }
    }

    /// Whether every call about `reference` fails, as a refused Keychain prompt does.
    func refuse(_ reference: String, _ isRefused: Bool = true) {
        state.withLock { state in
            if isRefused {
                state.refused.insert(reference)
            } else {
                state.refused.remove(reference)
            }
        }
    }

    func secret(for reference: String) throws -> String? {
        try state.withLock { state throws(SecretStoreError) in
            state.reads.append(reference)
            guard !state.refused.contains(reference) else { throw .keychain(errSecAuthFailed) }
            return state.stored[reference]
        }
    }

    func save(_ secret: String, for reference: String) throws {
        try state.withLock { state throws(SecretStoreError) in
            guard !state.refused.contains(reference) else { throw .keychain(errSecAuthFailed) }
            state.stored[reference] = secret
        }
    }

    func removeSecret(for reference: String) throws {
        state.withLock { $0.stored[reference] = nil }
    }
}

@Test func `a secret is read from the other store once, and kept while the store lives`() throws {
    let base = CountingSecrets()
    base.put("acme-token-1", for: "acme-jira")
    let secrets = RememberedSecrets(base)

    for _ in 0 ..< 3 {
        #expect(try secrets.secret(for: "acme-jira") == "acme-token-1")
    }
    // A change behind it is not seen until a save, a removal or a new store.
    base.put("acme-token-2", for: "acme-jira")

    #expect(try secrets.secret(for: "acme-jira") == "acme-token-1")
    #expect(base.reads == ["acme-jira"])
}

@Test func `a read that fails, or finds nothing, is not kept, so the next read asks the other store again`() throws {
    let base = CountingSecrets()
    let secrets = RememberedSecrets(base)
    base.refuse("acme-jira")

    #expect(throws: SecretStoreError.keychain(errSecAuthFailed)) { try secrets.secret(for: "acme-jira") }
    #expect(throws: SecretStoreError.keychain(errSecAuthFailed)) { try secrets.secret(for: "acme-jira") }
    base.refuse("acme-jira", false)
    #expect(try secrets.secret(for: "acme-jira") == nil)
    #expect(try secrets.secret(for: "acme-jira") == nil)
    base.put("acme-token-1", for: "acme-jira")
    #expect(try secrets.secret(for: "acme-jira") == "acme-token-1")
    #expect(try secrets.secret(for: "acme-jira") == "acme-token-1")

    #expect(base.reads == Array(repeating: "acme-jira", count: 5))
}

@Test func `saving keeps the new secret in the other store and in memory, with no read after it`() throws {
    let base = CountingSecrets()
    base.put("acme-token-1", for: "acme-jira")
    let secrets = RememberedSecrets(base)
    #expect(try secrets.secret(for: "acme-jira") == "acme-token-1")

    try secrets.save("acme-token-2", for: "acme-jira")

    #expect(try secrets.secret(for: "acme-jira") == "acme-token-2")
    #expect(base.stored("acme-jira") == "acme-token-2")
    #expect(base.reads == ["acme-jira"])
}

@Test func `a save the other store refuses keeps nothing, and the next read asks it again`() throws {
    let base = CountingSecrets()
    let secrets = RememberedSecrets(base)
    base.refuse("acme-jira")

    #expect(throws: SecretStoreError.keychain(errSecAuthFailed)) { try secrets.save("acme-token-1", for: "acme-jira") }
    base.refuse("acme-jira", false)

    #expect(try secrets.secret(for: "acme-jira") == nil)
    #expect(base.reads == ["acme-jira"])
}

@Test func `removing a secret makes the next read go to the other store`() throws {
    let base = CountingSecrets()
    base.put("acme-token-1", for: "acme-jira")
    let secrets = RememberedSecrets(base)
    #expect(try secrets.secret(for: "acme-jira") == "acme-token-1")

    try secrets.removeSecret(for: "acme-jira")

    #expect(base.stored("acme-jira") == nil)
    #expect(try secrets.secret(for: "acme-jira") == nil)
    #expect(base.reads == ["acme-jira", "acme-jira"])
}

@Test func `two references are kept apart`() throws {
    let base = CountingSecrets()
    base.put("acme-token", for: "acme-jira")
    base.put("personal-token", for: "personal-trello")
    let secrets = RememberedSecrets(base)

    for _ in 0 ..< 2 {
        #expect(try secrets.secret(for: "acme-jira") == "acme-token")
        #expect(try secrets.secret(for: "personal-trello") == "personal-token")
    }
    try secrets.save("acme-token-2", for: "acme-jira")
    try secrets.removeSecret(for: "acme-jira")

    #expect(try secrets.secret(for: "personal-trello") == "personal-token")
    #expect(base.reads == ["acme-jira", "personal-trello"])
}
