import DontBurnCore
import SwiftUI

// What the sheets about a project of the Tasks app share: the lines of their
// box, and in it the project there that takes the tasks or the time.

/// A line of a sheet's box: its name, with an optional note under it, and
/// its value at the end. Every line but the last has one under it.
struct SheetLine<Value: View>: View {
    private let name: LocalizedStringKey
    private let note: LocalizedStringKey?
    private let isLast: Bool
    private let value: Value

    init(
        _ name: LocalizedStringKey, note: LocalizedStringKey? = nil, isLast: Bool = false,
        @ViewBuilder value: () -> Value,
    ) {
        self.name = name
        self.note = note
        self.isLast = isLast
        self.value = value()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let note {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 0)
            value
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .padding(.vertical, note == nil ? 0 : 6)
        .overlay(alignment: .bottom) {
            if !isLast {
                Color.line.frame(height: 1)
            }
        }
    }
}

/// The project of the Tasks app to choose: a new one named after `project`,
/// private or not, or one of `scopes`.
struct ProjectThereLines: View {
    let project: Project
    let scopes: [TrackerScope]
    /// Whether a new one is among the choices.
    let canMakeScope: Bool
    @Binding var scope: String?
    @Binding var isPrivate: Bool
    /// Whether no line follows in the box.
    var isLast = false

    var body: some View {
        SheetLine("Project there", isLast: isLast && scope != nil) {
            Picker("Project there", selection: $scope) {
                if canMakeScope {
                    Text("New: \(project.name.shownName)").tag(String?.none)
                }
                ForEach(scopes, id: \.id) { scope in
                    Text(verbatim: scope.name).tag(Optional(scope.id))
                }
            }
            .labelsHidden()
            .buttonSizing(.fitted)
        }
        if scope == nil {
            SheetLine("Private in Tasks", note: "Agents in other projects don't see its tasks.", isLast: isLast) {
                Toggle("Private in Tasks", isOn: $isPrivate)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
    }
}
