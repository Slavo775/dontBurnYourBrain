// Spike helper for card #252. Not part of the app and not built by the check. See README.md.
// Build it once: swiftc -O Spikes/code-audit/ax.swift -o "$OUT/ax"
//   ax title <pid>          prints the menu bar item's AXTitle
//   ax panel <pid>          opens the compact panel, then closes it with Escape
//   ax window <pid> [stay]  opens the main window, shows Time review, types "abc" into an empty comment and
//                           deletes it, shows Today unless "stay", then closes the window
// Exit 0: done. Exit 2: the Mac was not free, nothing was done. Anything else: a failure, printed.
// It acts only through the accessibility API on the given process, and posts keys only to it.
import AppKit
import ApplicationServices
import IOKit

func say(_ line: String) {
    let format = DateFormatter()
    format.dateFormat = "HH:mm:ss.SSS"
    print("\(format.string(from: Date())) \(line)")
    fflush(stdout)
}

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func text(_ element: AXUIElement, _ name: String) -> String? {
    attribute(element, name) as? String
}

func children(_ element: AXUIElement) -> [AXUIElement] {
    attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

func owner(_ element: AXUIElement) -> pid_t? {
    var pid: pid_t = 0
    return AXUIElementGetPid(element, &pid) == .success ? pid : nil
}

func spin(_ seconds: Double) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Waits up to `seconds` for `condition`, running the run loop meanwhile.
func waitFor(_ seconds: Double, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() {
            return true
        }
        spin(0.05)
    }
    return condition()
}

/// Seconds since the last keyboard or mouse input, as `ioreg -c IOHIDSystem` prints HIDIdleTime.
func idleSeconds() -> Int {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
    defer { IOObjectRelease(service) }
    let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? NSNumber
    return Int((value?.uint64Value ?? 0) / 1_000_000_000)
}

/// Whether the screen is locked. No session counts as locked.
func isLocked() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    return session["CGSSessionScreenIsLocked"] as? Bool ?? false
}

@MainActor func frontmost() -> pid_t? {
    NSWorkspace.shared.frontmostApplication?.processIdentifier
}

/// The app's menu bar item: MenuBarAgent's windows, then groups, then items, never deeper.
@MainActor func menuBarItem(_ pid: pid_t) -> AXUIElement? {
    let agents = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
    guard let agent = agents.first else { return nil }
    let app = AXUIElementCreateApplication(agent.processIdentifier)
    for window in attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
        for group in children(window) {
            let item = children(group).first { text($0, kAXRoleAttribute) == "AXButton" && owner($0) == pid }
            if let item {
                return item
            }
        }
    }
    return nil
}

@MainActor func itemTitle(_ pid: pid_t) -> String {
    menuBarItem(pid).flatMap { text($0, kAXTitleAttribute) } ?? "?"
}

func windows(_ pid: pid_t) -> [AXUIElement] {
    attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
}

func isListed(_ element: AXUIElement, in list: [AXUIElement]) -> Bool {
    list.contains { CFEqual($0, element) }
}

/// The on-screen windows of `pid` at layer 101, where menus and the panel are.
func layer101(_ pid: pid_t) -> Set<Int> {
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return Set(info.filter {
        $0[kCGWindowOwnerPID as String] as? Int32 == pid && $0[kCGWindowLayer as String] as? Int == 101
    }.compactMap { $0[kCGWindowNumber as String] as? Int })
}

/// Why the Mac is not free for a step, or `nil` when it is.
@MainActor func notFree(_ pid: pid_t) -> String? {
    if isLocked() {
        return "screen locked"
    }
    let idle = idleSeconds()
    if idle < 10 {
        return "input \(idle) s ago"
    }
    if frontmost() == pid {
        return "the Dev app is in front"
    }
    return nil
}

/// Posts one key to `pid` from a HID event source, with its character set.
func post(_ character: String, code: CGKeyCode, to pid: pid_t) {
    let source = CGEventSource(stateID: .hidSystemState)
    for isDown in [true, false] {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else { continue }
        var units = Array(character.utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
        event.postToPid(pid)
    }
}

func all(in element: AXUIElement, depth: Int = 0, _ match: (AXUIElement) -> Bool) -> [AXUIElement] {
    var found = match(element) ? [element] : []
    guard depth < 30 else { return found }
    for child in children(element) {
        found += all(in: child, depth: depth + 1, match)
    }
    return found
}

/// The sidebar row of the main window that shows `title`.
func sidebarRow(_ window: AXUIElement, _ title: String) -> AXUIElement? {
    all(in: window) { text($0, kAXRoleAttribute) == "AXRow" }.first { row in
        !all(in: row) { text($0, kAXValueAttribute) == title || text($0, kAXTitleAttribute) == title }.isEmpty
    }
}

/// The first menu that opens, kept by the observer's callback. The callback runs on the main run loop,
/// the only thread that reads it, so the unchecked access is safe.
nonisolated(unsafe) var openedMenu: AXUIElement?

/// Opens the right-click menu with Show menu and presses its item `title`. Returns why it failed, or `nil`.
@MainActor func pressMenuItem(_ pid: pid_t, _ title: String) -> String? {
    guard let item = menuBarItem(pid) else { return "menu bar item not found" }
    var names: CFArray?
    AXUIElementCopyActionNames(item, &names)
    guard let show = (names as? [String])?.first(where: { $0.hasPrefix("Name:Show menu") }) else {
        return "no Show menu action"
    }
    var observer: AXObserver?
    AXObserverCreate(pid, { _, element, _, _ in openedMenu = openedMenu ?? element }, &observer)
    guard let observer else { return "no observer" }
    AXObserverAddNotification(observer, AXUIElementCreateApplication(pid), kAXMenuOpenedNotification as CFString, nil)
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
    let before = layer101(pid)
    func menuGone() -> Bool {
        layer101(pid).subtracting(before).isEmpty
    }
    AXUIElementPerformAction(item, show as CFString)
    guard waitFor(1, { openedMenu != nil && !menuGone() }), let menu = openedMenu, owner(menu) == pid else {
        if !menuGone() {
            post("\u{1B}", code: 53, to: pid)
        }
        _ = waitFor(2, menuGone)
        return "the menu did not open"
    }
    guard let entry = children(menu).first(where: { text($0, kAXTitleAttribute) == title }) else {
        AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        _ = waitFor(2, menuGone)
        return "no item \(title)"
    }
    AXUIElementPerformAction(entry, kAXPressAction as CFString)
    if !waitFor(2, menuGone) {
        AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        _ = waitFor(2, menuGone)
    }
    return nil
}

@MainActor func runPanel(_ pid: pid_t) -> Int32 {
    if let reason = notFree(pid) {
        say("not free: \(reason)")
        return 2
    }
    guard let item = menuBarItem(pid) else {
        say("menu bar item not found")
        return 3
    }
    let before = (title: itemTitle(pid), windows: windows(pid))
    let start = Date()
    AXUIElementPerformAction(item, kAXPressAction as CFString)
    var opened: AXUIElement?
    _ = waitFor(2) {
        opened = windows(pid).first { !isListed($0, in: before.windows) }
        return opened != nil
    }
    guard let panel = opened else {
        say("the panel did not open")
        return 4
    }
    say(String(format: "panel open after %.0f ms", Date().timeIntervalSince(start) * 1000))
    spin(1)
    let touched = idleSeconds() < 10
    if !isLocked(), isListed(panel, in: windows(pid)) {
        post("\u{1B}", code: 53, to: pid)
    }
    if !waitFor(1, { !isListed(panel, in: windows(pid)) }), isListed(panel, in: windows(pid)) {
        AXUIElementPerformAction(item, kAXPressAction as CFString)
    }
    let closed = waitFor(2) { !isListed(panel, in: windows(pid)) }
    spin(0.5)
    say("panel closed: \(closed); input during the step: \(touched); title \(before.title) -> \(itemTitle(pid))")
    return closed ? 0 : 5
}

/// Types "abc" at the end of `field`, then deletes it, each key only while `usable()`. Says how long each key
/// took to show in the field, and whether the field holds its old text again.
@MainActor func typeAndClear(_ field: AXUIElement, pid: pid_t, usable: () -> Bool) {
    let original = text(field, kAXValueAttribute) ?? ""
    AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    spin(0.3)
    guard attribute(field, kAXFocusedAttribute) as? Bool == true else {
        say("typing skipped: the comment field took no focus")
        return
    }
    var end = CFRange(location: original.utf16.count, length: 0)
    if let range = AXValueCreate(.cfRange, &end) {
        AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, range)
    }
    spin(0.2)
    // Each key's character and key code, and the text the field holds after it.
    let keys = [
        ("a", 0, "a"), ("b", 11, "ab"), ("c", 8, "abc"), ("\u{7F}", 51, "ab"), ("\u{7F}", 51, "a"), ("\u{7F}", 51, ""),
    ]
    var lags: [Int] = []
    for (character, code, after) in keys {
        guard usable() else { break }
        let sent = Date()
        post(character, code: CGKeyCode(code), to: pid)
        guard waitFor(2, { text(field, kAXValueAttribute) == original + after }) else {
            say("the field did not show the key as expected, no more keys sent")
            break
        }
        lags.append(Int(Date().timeIntervalSince(sent) * 1000))
    }
    spin(0.5)
    say("key-to-field ms: \(lags); field holds its old text again: \(text(field, kAXValueAttribute) == original)")
}

@MainActor func closeWindow(_ window: AXUIElement, pid: pid_t, title: String, _ why: String) -> Int32 {
    if let button = attribute(window, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() {
        // The type was checked on the line above.
        AXUIElementPerformAction(unsafeDowncast(button, to: AXUIElement.self), kAXPressAction as CFString)
    }
    let gone = waitFor(2) { !isListed(window, in: windows(pid)) }
    let handedBack = waitFor(2) { frontmost() != pid }
    say("\(why); window closed: \(gone); front given back: \(handedBack); title \(title) -> \(itemTitle(pid))")
    return gone ? 0 : 9
}

/// Opens the main window from the right-click menu, and returns it once it is listed.
@MainActor func openMainWindow(_ pid: pid_t, besides before: [AXUIElement]) -> AXUIElement? {
    let start = Date()
    if let failure = pressMenuItem(pid, "Open the window") {
        say(failure)
        return nil
    }
    var opened: AXUIElement?
    _ = waitFor(3) {
        opened = windows(pid).first { !isListed($0, in: before) && text($0, kAXSubroleAttribute) == "AXStandardWindow" }
        return opened != nil
    }
    say(opened == nil ? "the main window did not open"
        : String(format: "main window open after %.0f ms", Date().timeIntervalSince(start) * 1000))
    return opened
}

/// Selects the sidebar's `review` row, then types into an empty comment field and clears it.
@MainActor func showReviewAndType(_ review: AXUIElement, in window: AXUIElement, pid: pid_t, usable: () -> Bool) {
    let shown = Date()
    AXUIElementSetAttributeValue(review, kAXSelectedAttribute as CFString, kCFBooleanTrue)
    var field: AXUIElement?
    _ = waitFor(5) {
        let fields = all(in: window) { (text($0, kAXDescriptionAttribute) ?? "").hasPrefix("Comment for") }
        field = fields.first { (text($0, kAXValueAttribute) ?? "").isEmpty }
        return field != nil
    }
    say(String(format: "Time review shown after %.0f ms", Date().timeIntervalSince(shown) * 1000))
    if let field, idleSeconds() >= 10, usable() {
        typeAndClear(field, pid: pid, usable: usable)
    } else {
        say("typing skipped: no empty comment field, or the Mac was not free")
    }
}

@MainActor func runWindow(_ pid: pid_t, stay: Bool) -> Int32 {
    if let reason = notFree(pid) {
        say("not free: \(reason)")
        return 2
    }
    let before = windows(pid)
    if before.contains(where: { text($0, kAXSubroleAttribute) == "AXStandardWindow" }) {
        say("a window of the app that can become main is already open")
        return 6
    }
    let title = itemTitle(pid)
    guard let window = openMainWindow(pid, besides: before) else { return 7 }
    // The window came forward by design, so the app may be in front from here until it closes.
    func usable() -> Bool {
        !isLocked() && isListed(window, in: windows(pid))
    }
    spin(1)
    guard idleSeconds() >= 10, usable(), let review = sidebarRow(window, "Time review") else {
        return closeWindow(window, pid: pid, title: title, "Time review not reached, closed on the page it opened on")
    }
    showReviewAndType(review, in: window, pid: pid, usable: usable)
    if stay {
        return closeWindow(window, pid: pid, title: title, "left on Time review")
    }
    // A posted key counts as input too, so the next step waits 10 s after the last one.
    let typed = Date()
    let free = waitFor(30) { !isLocked() && idleSeconds() >= 10 && Date().timeIntervalSince(typed) >= 10 }
    guard free, usable(), let today = sidebarRow(window, "Today") else {
        return closeWindow(window, pid: pid, title: title, "not free for Today, closed on Time review")
    }
    AXUIElementSetAttributeValue(today, kAXSelectedAttribute as CFString, kCFBooleanTrue)
    spin(2)
    return closeWindow(window, pid: pid, title: title, "back on Today")
}

let arguments = CommandLine.arguments
guard arguments.count >= 3, let pid = pid_t(arguments[2]) else {
    print("usage: ax title|panel|window <pid> [stay]")
    exit(64)
}

guard AXIsProcessTrusted() else {
    print("the app this runs in has no Accessibility permission")
    exit(5)
}

switch arguments[1] {
case "title":
    print(waitFor(5) { menuBarItem(pid) != nil } ? itemTitle(pid) : "menu bar item not found")
case "panel":
    exit(runPanel(pid))
case "window":
    exit(runWindow(pid, stay: arguments.count > 3 && arguments[3] == "stay"))
default:
    print("usage: ax title|panel|window <pid> [stay]")
    exit(64)
}
