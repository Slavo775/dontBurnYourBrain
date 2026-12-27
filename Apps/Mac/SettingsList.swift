import SwiftUI

/// A Settings page of items that come and go: their list on the left with +
/// and − under it, a divider, and the chosen item on the right.
struct SettingsList<Items: View, Bar: View, Detail: View>: View {
    private let width: CGFloat
    private let items: Items
    private let bar: Bar
    private let detail: Detail

    /// The `List` of the items, `width` wide, over `bar`, its ``ListBarButton``s, beside `detail`.
    init(
        width: CGFloat = 220, @ViewBuilder items: () -> Items, @ViewBuilder bar: () -> Bar,
        @ViewBuilder detail: () -> Detail,
    ) {
        self.width = width
        self.items = items()
        self.bar = bar()
        self.detail = detail()
    }

    var body: some View {
        HStack(spacing: 0) {
            items
                .listStyle(.sidebar)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        Divider()
                        HStack(spacing: 0) {
                            bar
                            Spacer()
                        }
                        .buttonStyle(.borderless)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                    }
                }
                // The sidebar material would otherwise run up under the tab bar.
                .clipped()
                .frame(width: width)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// + or − under a Settings list.
struct ListBarButton: View {
    /// What it does.
    enum Kind: String {
        case add = "plus"
        case remove = "minus"
    }

    private let kind: Kind
    private let label: LocalizedStringKey
    private let action: () -> Void

    /// + or − with `label` for VoiceOver.
    init(_ kind: Kind, _ label: LocalizedStringKey, action: @escaping () -> Void) {
        self.kind = kind
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: kind.rawValue)
                .listBarIcon()
        }
        .accessibilityLabel(label)
    }
}

extension View {
    /// Room to press for a symbol under a Settings list.
    func listBarIcon() -> some View {
        frame(width: 30, height: 26)
            .contentShape(Rectangle())
    }
}
