import AppKit
import DontBurnCore
import Observation
import os
import SwiftUI

/// The owner's other tools that are on this Mac, as of the last look, and the way to them.
///
/// A tool that is missing, or whose version does not know its address yet, is
/// offered nowhere. The app looks again whenever the panel, the right-click
/// menu or the main window opens and whenever it becomes active, because a
/// tool can come, go or be updated while it runs. It never opens one by itself.
@MainActor
@Observable
final class OtherTools {
    /// The tools to offer, in the order of ``DontBurnCore/OtherTool``.
    private(set) var here: [OtherTool] = []
    /// The address of the Tasks app's timesheet, or `nil` while that app is
    /// missing or its version does not know it.
    private(set) var timesheet: URL?
    /// Called when a tool is brought to the front, which the panel would cover.
    @ObservationIgnored var onOpen: (() -> Void)?

    /// The tools a check reads as not on this Mac.
    private let notInstalled: Set<OtherTool>
    /// Where the app with a bundle identifier is, or `nil` when it is not on this Mac.
    private let locate: (String) -> URL?
    private let log = Logger.app("tools")
    @ObservationIgnored private var becameActive: (any NSObjectProtocol)?

    /// The tools of the apps that `locate` finds, without those in `notInstalled`.
    init(
        notInstalled: Set<OtherTool> = [],
        locate: @escaping (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
    ) {
        self.notInstalled = notInstalled
        self.locate = locate
        becameActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    /// Looks which tools there are now.
    func look() {
        let found = OtherTool.allCases.filter { app(of: $0) != nil }
        if found != here {
            here = found
        }
        let isKnown = app(of: .tasks, since: TasksApp.timesheetVersion) != nil
        if isKnown != (timesheet != nil) {
            timesheet = isKnown ? TasksApp.timesheetAddress : nil
        }
    }

    /// Brings `tool` to the front, on `address` or as he left it, only ever because the owner asked.
    func open(_ tool: OtherTool, at address: URL? = nil) {
        guard let address = address ?? tool.address, let app = app(of: tool) else {
            // Gone since the last look.
            look()
            return
        }
        onOpen?()
        Task { [log] in
            do {
                // Given to the tool's own app, so no other one that takes its scheme gets the address.
                _ = try await NSWorkspace.shared.open(
                    [address], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration(),
                )
            } catch {
                log.error("""
                \(tool.name, privacy: .public) was not opened: \(error.localizedDescription, privacy: .public)
                """)
            }
        }
    }

    /// Where the app that answers for `tool` is, or `nil` when it is not on
    /// this Mac or does not know the tool's address, or is older than `version`.
    private func app(of tool: OtherTool, since version: String? = nil) -> URL? {
        guard !notInstalled.contains(tool), let app = locate(tool.bundleIdentifier),
              // From the file each time: a `Bundle` keeps what it read first, and an update may have changed it.
              let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              tool.isAnswered(by: info, since: version)
        else { return nil }
        return app
    }
}

/// What brings the owner's other tools to the front, one button each, or
/// nothing while none is on this Mac.
struct OtherToolButtons: View {
    let tools: OtherTools

    var body: some View {
        ForEach(tools.here) { tool in
            Button("Open \(tool.name)") { tools.open(tool) }
        }
    }
}

/// The same as rows of the main window's sidebar, under a heading. They are
/// buttons and no pages, so none is ever the chosen row.
struct OtherToolRows: View {
    let tools: OtherTools

    var body: some View {
        Section("Other tools") {
            ForEach(tools.here) { tool in
                Button { tools.open(tool) } label: {
                    Label { Text(verbatim: tool.name) } icon: { Image(systemName: "arrow.up.forward.app") }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(tool.name)")
            }
        }
    }
}

/// What opens a session of the panel in the owner's other tools: the session
/// itself in AI Session Lab, and its project in Tasks and in insight-flow. A
/// tool that has nothing to show for it is left out.
struct OpenSessionButtons: View {
    let row: SessionList.Row
    let tools: OtherTools

    var body: some View {
        ForEach(tools.here) { tool in
            if let address = tool.address(ofSession: row.id, in: row.folder) {
                Button { tools.open(tool, at: address) } label: {
                    if tool == .sessionLab {
                        Text("Open the session in \(tool.name)")
                    } else {
                        Text("Open the project in \(tool.name)")
                    }
                }
            }
        }
    }
}

/// The right-click menu of a session's row, with ``OpenSessionButtons``. While
/// none of the tools has something to show for it, the menu is empty, and
/// macOS shows none. It is always attached, so the row stays the same view
/// when a tool comes or goes.
struct OpenSessionMenu: ViewModifier {
    let row: SessionList.Row
    let tools: OtherTools?

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .contextMenu {
                if let tools {
                    OpenSessionButtons(row: row, tools: tools)
                }
            }
    }
}
