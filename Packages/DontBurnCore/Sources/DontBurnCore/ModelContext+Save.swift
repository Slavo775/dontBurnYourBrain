import SwiftData

extension ModelContext {
    /// Saves the changes, or, when that fails, takes them all back and throws the reason.
    func saveOrRollBack() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
