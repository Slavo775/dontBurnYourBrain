@testable import DontBurnCore
import Synchronization

/// Secrets in memory that keep every call that changes them, and refuse to save or to remove when told to.
final class RecordingSecrets: SecretStoring {
    struct Refusal: Error {}

    private let kept = InMemorySecrets()
    private let calls = Mutex([String]())
    private let refusesSave: Mutex<Bool>
    private let refusesRemoval: Bool

    init(refusesSave: Bool = false, refusesRemoval: Bool = false) {
        self.refusesSave = Mutex(refusesSave)
        self.refusesRemoval = refusesRemoval
    }

    var log: [String] {
        calls.withLock { $0 }
    }

    /// Whether every save fails from now on.
    func refuseSaves(_ isRefused: Bool) {
        refusesSave.withLock { $0 = isRefused }
    }

    /// Holds `secret` under `reference` as if it was there before, so it is in no log.
    func put(_ secret: String, for reference: String) {
        kept.save(secret, for: reference)
    }

    func secret(for reference: String) -> String? {
        kept.secret(for: reference)
    }

    func save(_ secret: String, for reference: String) throws {
        calls.withLock { $0.append("save \(reference)") }
        guard !refusesSave.withLock({ $0 }) else { throw Refusal() }
        kept.save(secret, for: reference)
    }

    func removeSecret(for reference: String) throws {
        calls.withLock { $0.append("remove \(reference)") }
        guard !refusesRemoval else { throw Refusal() }
        kept.removeSecret(for: reference)
    }
}
