import SwiftUI

extension View {
    /// The form drawn as a sheet of the window: in groups, as wide as every
    /// other form sheet, over `buttons`.
    func formSheet(@ViewBuilder buttons: () -> some View) -> some View {
        formStyle(.grouped)
            // An inset rather than a row under the form, so the form's background
            // runs on under the buttons, with no seam in dark.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                buttons()
                    .padding()
            }
            .frame(width: 440)
    }
}

/// Cancel, which closes the sheet, and the button that does what it is for.
/// Escape cancels, and Return does it.
struct SheetButtons: View {
    private let confirm: LocalizedStringKey
    private let isDisabled: Bool
    private let action: () -> Void

    @Environment(\.dismiss) private var dismiss

    /// `confirm` names the button that runs `action`, which closes the sheet itself once it is done.
    init(_ confirm: LocalizedStringKey, isDisabled: Bool = false, action: @escaping () -> Void) {
        self.confirm = confirm
        self.isDisabled = isDisabled
        self.action = action
    }

    var body: some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button(confirm, action: action)
                .keyboardShortcut(.defaultAction)
                .disabled(isDisabled)
        }
    }
}
