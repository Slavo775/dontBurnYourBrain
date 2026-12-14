import AppKit
import DontBurnCore
import SwiftUI

extension View {
    /// Gives `picker`'s keys, as ``IssuePicker/handle(_:close:take:)`` reads
    /// them, to a picker shown in a window of the app's own, such as a sheet,
    /// while that window is key. The panel hands them over itself.
    func issuePickerKeys(
        _ picker: IssuePicker, close: @escaping @MainActor () -> Void,
        take: @escaping @MainActor (IssuePicker.Row) -> Void,
    ) -> some View {
        modifier(IssuePickerKeys(picker: picker, close: close, take: take))
    }
}

/// See ``SwiftUICore/View/issuePickerKeys(_:close:take:)``.
private struct IssuePickerKeys: ViewModifier {
    let picker: IssuePicker
    let close: @MainActor () -> Void
    let take: @MainActor (IssuePicker.Row) -> Void

    @State private var monitor: Any?
    /// An empty view in the picker's own window. A picker that opens as a
    /// new sheet appears before its window is key, so the window is read
    /// when a key comes, never when the picker appears.
    @State private var anchor = NSView()

    func body(content: Content) -> some View {
        content
            .background(WindowAnchor(view: anchor))
            .onAppear {
                // Only this app's own keys, so no permission is needed.
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [anchor, picker, close, take] event in
                    let isUsed = MainActor.assumeIsolated {
                        // Keys go to the key window, so only keys sent to the picker's own window are its.
                        guard let window = anchor.window, event.window === window else { return false }
                        return picker.handle(event, close: close, take: take) == true
                    }
                    return isUsed ? nil : event
                }
            }
            .onDisappear {
                if let monitor {
                    NSEvent.removeMonitor(monitor)
                }
                monitor = nil
            }
    }
}

/// Puts `view` into the window it is shown in, so `view.window` names it.
private struct WindowAnchor: NSViewRepresentable {
    let view: NSView

    func makeNSView(context _: Context) -> NSView {
        view
    }

    func updateNSView(_: NSView, context _: Context) {}
}
