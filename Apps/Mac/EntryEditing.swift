import DontBurnCore
import os
import SwiftData
import SwiftUI

/// What a page is doing to one of its entries, shown by ``EntryEditingDialogs``.
struct EntryEditing {
    /// The entry sheet, for a new entry or a stored one.
    var form: EntryForm.Mode?
    /// The entry the split sheet is about.
    var splitting: TimeEntry?
    /// The entry the page asks about before it deletes it.
    var deleting: TimeEntry?
    /// Why the last entry was not deleted.
    var refusal: EntryChangeError?
}

/// The sheets and dialogs that add, correct, split and delete an entry, for
/// a page that lists entries: a day, or a task's detail.
struct EntryEditingDialogs: ViewModifier {
    @Binding var editing: EntryEditing
    /// The own task whose intervals the page lists, or `nil` for any entries, see ``EntryForm``.
    var task: OwnTask?
    let context: ModelContext
    let fixedTime: Date?
    /// "Delete this entry?", in the page's words.
    let question: LocalizedStringKey
    /// The sentence under the question, which says what goes.
    let loss: (TimeEntry) -> Text
    /// Deletes an entry.
    let delete: (TimeEntry) throws -> Void
    /// Called after each change.
    let onChange: () -> Void
    /// Called with an entry the sheet added, after `onChange`.
    var added: (TimeEntry) -> Void = { _ in }

    func body(content: Content) -> some View {
        content
            .sheet(item: $editing.form) { mode in
                EntryForm(
                    mode: mode, task: task, context: context, fixedTime: fixedTime, onChange: onChange, added: added,
                )
            }
            .sheet(item: $editing.splitting) { entry in
                SplitForm(entry: entry, context: context, fixedTime: fixedTime, onChange: onChange)
            }
            .confirmationDialog(
                question, isPresented: $editing.deleting.isPresent, presenting: editing.deleting,
            ) { entry in
                Button("Delete", role: .destructive) {
                    remove(entry)
                }
                // Return confirms, with Keyboard navigation off too, and Escape cancels. A destructive button
                // takes the default only beside a Cancel of our own: with macOS's, the dialog has none.
                .keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            } message: { entry in
                loss(entry)
            }
            .alert(
                "The entry was not deleted", isPresented: $editing.refusal.isPresent, presenting: editing.refusal,
            ) { _ in
                Button("OK") {}
            } message: { error in
                Text(error.sentence)
            }
    }

    private func remove(_ entry: TimeEntry) {
        do {
            try delete(entry)
        } catch let error as EntryChangeError {
            editing.refusal = error
        } catch {
            Logger.app("entries").error("Could not delete an entry: \(error.localizedDescription)")
        }
        onChange()
    }
}
