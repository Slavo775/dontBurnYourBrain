@testable import DontBurnCore
import Foundation
import Testing

// Card #263: a team's signature keeps the sign-ins in the data protection
// keychain and moves the older ones there once. Without a team they stay in
// the login keychain. The stores are fakes, and the tokens are made up.

/// The two keychains of a Mac, and the app's secrets over them.
private struct Keychains {
    let protected = CountingSecrets()
    let login = CountingSecrets()
    let secrets: AppSecrets

    init(hasTeam: Bool) {
        secrets = AppSecrets(protected: protected, login: login, canProtect: hasTeam)
    }
}

@Test func `without a team the login keychain is used as before, and the other one never asked`() throws {
    let keychains = Keychains(hasTeam: false)
    keychains.login.put("made-up-token", for: "acme-jira")

    #expect(keychains.secrets.asksForPassword)
    #expect(try keychains.secrets.store.secret(for: "acme-jira") == "made-up-token")
    #expect(try keychains.secrets.store.secret(for: "acme-jira") == "made-up-token")
    try keychains.secrets.store.save("made-up-key", for: "personal-trello")

    // Read once, because each read may ask for the login password.
    #expect(keychains.login.reads == ["acme-jira"])
    #expect(keychains.login.stored("personal-trello") == "made-up-key")
    #expect(keychains.protected.reads.isEmpty)
    #expect(keychains.protected.stored("personal-trello") == nil)
}

@Test func `with a team a sign-in is saved protected, and read again each time with nothing kept in memory`() throws {
    let keychains = Keychains(hasTeam: true)

    try keychains.secrets.store.save("made-up-token", for: "acme-jira")
    #expect(try keychains.secrets.store.secret(for: "acme-jira") == "made-up-token")
    keychains.protected.put("made-up-token-2", for: "acme-jira")

    #expect(!keychains.secrets.asksForPassword)
    #expect(try keychains.secrets.store.secret(for: "acme-jira") == "made-up-token-2")
    #expect(keychains.login.stored("acme-jira") == nil)
    #expect(keychains.login.reads.isEmpty)
}

@Test func `with a team an older sign-in moves at its first read, and the login keychain is asked once`() throws {
    let keychains = Keychains(hasTeam: true)
    keychains.login.put("made-up-token", for: "acme-jira")
    keychains.login.put("made-up-key", for: "personal-trello")

    for _ in 0 ..< 3 {
        #expect(try keychains.secrets.store.secret(for: "acme-jira") == "made-up-token")
    }

    #expect(keychains.protected.stored("acme-jira") == "made-up-token")
    #expect(keychains.login.stored("acme-jira") == nil)
    #expect(keychains.login.reads == ["acme-jira"])
    // One nobody asked for stays where it is until it is.
    #expect(keychains.login.stored("personal-trello") == "made-up-key")
    #expect(try keychains.secrets.store.secret(for: "globex-jira") == nil)
}

@Test func `a move that fails gives the sign-in all the same, keeps it where it was, and is tried again`() throws {
    let protected = RecordingSecrets(refusesSave: true)
    let login = CountingSecrets()
    login.put("made-up-token", for: "acme-jira")
    let secrets = MovingSecrets(from: login, to: protected)

    #expect(try secrets.secret(for: "acme-jira") == "made-up-token")
    #expect(login.stored("acme-jira") == "made-up-token")

    protected.refuseSaves(false)
    #expect(try secrets.secret(for: "acme-jira") == "made-up-token")
    #expect(protected.secret(for: "acme-jira") == "made-up-token")
    #expect(login.stored("acme-jira") == nil)
}

@Test func `a sign-in the new store does not give back as it was stays in the older one`() throws {
    let login = CountingSecrets()
    login.put("made-up-token", for: "acme-jira")
    let secrets = MovingSecrets(from: login, to: ForgetfulSecrets())

    #expect(try secrets.secret(for: "acme-jira") == "made-up-token")

    #expect(login.stored("acme-jira") == "made-up-token")
}

@Test func `a read the Keychain refuses fails, and moves nothing`() {
    let keychains = Keychains(hasTeam: true)
    keychains.login.put("made-up-token", for: "acme-jira")
    keychains.login.refuse("acme-jira")

    #expect(throws: SecretStoreError.keychain(errSecAuthFailed)) {
        try keychains.secrets.store.secret(for: "acme-jira")
    }
    #expect(keychains.protected.stored("acme-jira") == nil)

    keychains.login.refuse("acme-jira", false)
    keychains.protected.refuse("acme-jira")
    // The protected one is locked, so the older one is not taken for it.
    #expect(throws: SecretStoreError.keychain(errSecAuthFailed)) {
        try keychains.secrets.store.secret(for: "acme-jira")
    }
    #expect(keychains.login.reads == ["acme-jira"])
}

@Test func `a new sign-in replaces an older one that never moved, and a removal takes both`() throws {
    let keychains = Keychains(hasTeam: true)
    keychains.login.put("made-up-token", for: "acme-jira")
    keychains.login.put("made-up-key", for: "personal-trello")
    keychains.protected.put("made-up-key-2", for: "personal-trello")

    try keychains.secrets.store.save("made-up-token-2", for: "acme-jira")
    try keychains.secrets.store.removeSecret(for: "personal-trello")

    #expect(keychains.protected.stored("acme-jira") == "made-up-token-2")
    #expect(keychains.login.stored("acme-jira") == nil)
    #expect(keychains.protected.stored("personal-trello") == nil)
    #expect(keychains.login.stored("personal-trello") == nil)
}

@Test(arguments: [true, false])
func `a removal one store refuses still reaches the other, and says that it failed`(isOlderRefusing: Bool) {
    let older = RecordingSecrets(refusesRemoval: isOlderRefusing)
    let current = RecordingSecrets(refusesRemoval: !isOlderRefusing)
    older.put("made-up-token", for: "acme-jira")
    current.put("made-up-token", for: "acme-jira")
    let secrets = MovingSecrets(from: older, to: current)

    #expect(throws: RecordingSecrets.Refusal.self) { try secrets.removeSecret(for: "acme-jira") }

    #expect(older.log == ["remove acme-jira"])
    #expect(current.log == ["remove acme-jira"])
}

// The signature decides, never a keychain's answer: on macOS 27 a keychain
// tells an app without a group that an item is not there, and refuses only a save.

private let devApp = "io.github.slavo775.dontburn.dev"

@Test func `an app signed with a keychain group of its own may use the protected keychain`() {
    #expect(KeychainSecrets.canProtect(service: "\(devApp).trackers", groups: ["TEAM123456.\(devApp)"]))
    #expect(KeychainSecrets.canProtect(
        service: "\(devApp).trackers", groups: ["TEAM123456.example.other", "TEAM123456.\(devApp)"],
    ))
}

@Test(arguments: [
    [], ["TEAM123456.example.other"], ["TEAM123456.io.github.slavo775.dontburn.de"], [devApp], ["TEAM123456"],
    [".\(devApp)"], ["TEAM123456."], [""], ["."],
])
func `without a keychain group of its own an app may not`(groups: [String]) {
    #expect(!KeychainSecrets.canProtect(service: "\(devApp).trackers", groups: groups))
}

@Test func `a program whose signature names no group, as this test, may not`() {
    #expect(!KeychainSecrets.canProtect(service: "\(devApp).trackers"))
}

/// A store that says it kept a secret and gives none back.
private struct ForgetfulSecrets: SecretStoring {
    func secret(for _: String) -> String? {
        nil
    }

    func save(_: String, for _: String) {}

    func removeSecret(for _: String) {}
}
