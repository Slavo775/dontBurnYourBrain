import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The comment for the tracker in the prototype's outlined field. What he
/// types is saved as ``DontBurnCore/CommentDrafts`` says: after a pause, and
/// at once when the field is left or Return is pressed.
struct CommentField: View {
    let row: TimeReview.Row
    /// The row's issue key, which VoiceOver names.
    let key: String
    let drafts: CommentDrafts

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Comment", text: text, prompt: Text("Add a comment"))
            .textFieldStyle(.plain)
            .lineLimit(1)
            .focused($isFocused)
            .onSubmit { drafts.leave(row) }
            .onChange(of: isFocused) {
                if !isFocused {
                    drafts.leave(row)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.surface, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.line))
            .accessibilityLabel(Text("Comment for \(key)"))
    }

    private var text: Binding<String> {
        Binding(get: { drafts.text(of: row) }, set: { typed in
            drafts.type(typed, over: row, at: .now)
            // Not the view's task, which would end with the page. After each key but the last, it finds
            // the pause not over yet.
            Task {
                try? await Task.sleep(for: .seconds(CommentDrafts.pause))
                drafts.savePaused(at: .now)
            }
        })
    }
}

extension CommentDrafts {
    /// Drafts kept in the store of `context`. One that can't be kept is logged.
    convenience init(savingIn context: ModelContext) {
        self.init { row, text in
            do {
                try row.keep(comment: text, in: context)
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                    .error("Could not keep a comment: \(error.localizedDescription)")
            }
        }
    }
}

extension View {
    /// Saves what waits in `drafts` as this page goes away and as the app
    /// quits, so nothing typed is lost within the pause. A closed window keeps
    /// its page, whose pause then ends as it would have.
    func savesComments(of drafts: CommentDrafts) -> some View {
        onDisappear { drafts.leaveAll() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                drafts.saveAll()
            }
    }
}
