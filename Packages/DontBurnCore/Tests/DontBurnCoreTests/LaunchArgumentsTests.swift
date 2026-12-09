@testable import DontBurnCore
import Foundation
import Testing

/// 2026-01-15 08:41:30 UTC, the instant the screenshot argument names.
private let screenshotInstant = Date(timeIntervalSince1970: 1_768_466_490)

@Test(arguments: [
    "2026-01-15T09:41:30+01:00",
    "2026-01-15T08:41:30Z",
    "2026-01-15T03:11:30-05:30",
    "2026-01-15T10:40:30+01:59",
    "2026-01-15T22:41:30+14:00",
    "2026-01-14T14:41:30-18:00",
    "2026-01-15T08:41:30-00:00",
])
func `fixed time names the same instant whatever offset it is written with`(raw: String) {
    #expect(FixedTime.date(from: raw) == screenshotInstant)
}

@Test func `fixed time accepts February 29 in a leap year`() {
    #expect(FixedTime.date(from: "2028-02-29T12:00:00Z") == Date(timeIntervalSince1970: 1_835_438_400))
}

@Test(arguments: [
    "2026-02-29T12:00:00Z",
    "2026-02-30T12:00:00Z",
    "2026-04-31T12:00:00Z",
    "2026-00-15T12:00:00Z",
    "2026-13-15T12:00:00Z",
    "2026-01-00T12:00:00Z",
    "2026-01-15T24:00:00Z",
    "2026-01-15T25:00:00Z",
    "2026-01-15T09:60:00Z",
    "2026-01-15T09:41:60Z",
    "0000-01-15T09:41:30Z",
])
func `fixed time rejects a date or time that does not exist`(raw: String) {
    #expect(FixedTime.date(from: raw) == nil)
}

@Test(arguments: ["+18:01", "-18:01", "+19:00", "+25:00", "-99:00"])
func `fixed time rejects an offset beyond eighteen hours`(offset: String) {
    #expect(FixedTime.date(from: "2026-01-15T09:41:30\(offset)") == nil)
}

@Test(arguments: ["+00:60", "+00:99", "-05:60"])
func `fixed time rejects offset minutes of 60 or more`(offset: String) {
    #expect(FixedTime.date(from: "2026-01-15T09:41:30\(offset)") == nil)
}

@Test(arguments: [
    "",
    "garbage",
    "2026-01-15T09:41:30",
    "2026-01-15 09:41:30Z",
    "2026-01-15t09:41:30Z",
    "2026-01-15T09:41:30z",
    "2026-01-15T09:41:30.5Z",
    "2026-01-15T09:41Z",
    "2026-1-15T09:41:30Z",
    "2026-01-15T09:41:30+0100",
    "2026-01-15T09:41:30+01",
    "2026-01-15T09:41:30\u{2212}05:30",
    " 2026-01-15T09:41:30Z",
    "2026-01-15T09:41:30Z ",
    "2026-01-15T09:41:30Z\n",
    "2026-01-15T09:41:30Zjunk",
    "x2026-01-15T09:41:30Z",
    "+2026-01-15T09:41:30Z",
    "12026-01-15T09:41:30Z",
])
func `fixed time rejects any other shape`(raw: String) {
    #expect(FixedTime.date(from: raw) == nil)
}

@Test(arguments: [
    // Arabic-Indic digits.
    "\u{662}\u{660}\u{662}\u{666}-01-15T09:41:30Z",
    // Fullwidth digits.
    "2026-01-15T\u{FF10}\u{FF19}:41:30Z",
    // Devanagari digits in the offset.
    "2026-01-15T09:41:30+\u{966}\u{967}:00",
])
func `fixed time accepts only ASCII digits`(raw: String) {
    #expect(FixedTime.date(from: raw) == nil)
}

@Test func `the length limit leaves room for the longest valid value`() {
    #expect("2026-01-15T09:41:30+01:00".utf8.count <= FixedTime.maximumLength)
}

@Test func `fixed time rejects a value longer than the limit`() {
    let padded = "2026-01-15T09:41:30Z" + String(repeating: " ", count: FixedTime.maximumLength)
    let huge = String(repeating: "2026-01-15T09:41:30Z", count: 100_000)

    #expect(FixedTime.date(from: padded) == nil)
    #expect(FixedTime.date(from: huge) == nil)
}

@Test(arguments: [("light", Appearance.light), ("dark", Appearance.dark)])
func `appearance reads light and dark`(raw: String, appearance: Appearance) {
    #expect(Appearance(rawValue: raw) == appearance)
}

@Test(arguments: ["", "purple", "Light", "DARK", " dark", "dark ", "auto", "system"])
func `appearance ignores any other value, so the app follows the system`(raw: String) {
    #expect(Appearance(rawValue: raw) == nil)
}

// MARK: - The stand-in for apps that are not installed

@Test(arguments: [
    ("com.googlecode.iterm2", [TerminalApp.iTerm2]),
    ("com.apple.Terminal", [.terminal]),
    ("com.microsoft.VSCode", [.visualStudioCode]),
    ("com.todesktop.230313mzl4w4u92", [.cursor]),
    ("com.apple.Terminal,com.googlecode.iterm2", [.terminal, .iTerm2]),
    ("com.googlecode.iterm2,com.apple.Terminal", [.terminal, .iTerm2]),
] as [(String, [TerminalApp])])
func `the not-installed stand-in names each app by its bundle identifier, separated by commas`(
    raw: String, apps: [TerminalApp],
) {
    #expect(InstalledStandIn.notInstalled(from: raw) == Set(apps))
}

@Test func `the not-installed stand-in can name every app at once, within its length limit`() {
    let every = TerminalApp.allCases.map(\.rawValue).joined(separator: ",")

    #expect(every.utf8.count <= InstalledStandIn.maximumLength)
    #expect(InstalledStandIn.notInstalled(from: every) == Set(TerminalApp.allCases))
}

@Test(arguments: [
    ("com.apple.Terminal,,com.googlecode.iterm2", [TerminalApp.terminal, .iTerm2]),
    (",com.apple.Terminal,", [.terminal]),
    ("com.apple.Terminal,com.apple.Terminal", [.terminal]),
    ("com.apple.Terminal,com.example.unknown", [.terminal]),
    ("com.example.unknown,com.googlecode.iterm2,Terminal", [.iTerm2]),
] as [(String, [TerminalApp])])
func `the not-installed stand-in skips empty and unknown names, and names an app once`(
    raw: String, apps: [TerminalApp],
) {
    #expect(InstalledStandIn.notInstalled(from: raw) == Set(apps))
}

@Test(arguments: [
    "",
    ",",
    ",,,",
    "Terminal",
    "iTerm2",
    "com.apple.terminal",
    "COM.GOOGLECODE.ITERM2",
    " com.apple.Terminal",
    "com.apple.Terminal ",
    "com.apple.Terminal\n",
    "com.apple.Terminal , com.googlecode.iterm2",
    "com.apple.Terminal;com.googlecode.iterm2",
    "com.apple.Terminal com.googlecode.iterm2",
    "com.apple.Terminal.app",
    "xcom.apple.Terminal",
    "com.apple",
    "com.apple.Terminal\u{0}",
    "com.apple.Termin\u{430}l",
])
func `the not-installed stand-in matches a bundle identifier only exactly`(raw: String) {
    #expect(InstalledStandIn.notInstalled(from: raw).isEmpty)
}

@Test func `the not-installed stand-in reads a value of exactly its length limit`() {
    let terminal = TerminalApp.terminal.rawValue
    let padded = String(repeating: ",", count: InstalledStandIn.maximumLength - terminal.utf8.count) + terminal

    #expect(padded.utf8.count == InstalledStandIn.maximumLength)
    #expect(InstalledStandIn.notInstalled(from: padded) == [.terminal])
}

@Test func `the not-installed stand-in names nothing when its value is longer than the limit`() {
    let terminal = TerminalApp.terminal.rawValue
    let oneOver = String(repeating: ",", count: InstalledStandIn.maximumLength + 1 - terminal.utf8.count) + terminal
    let huge = String(repeating: "com.apple.Terminal,", count: 100_000)

    #expect(oneOver.utf8.count == InstalledStandIn.maximumLength + 1)
    #expect(InstalledStandIn.notInstalled(from: oneOver).isEmpty)
    #expect(InstalledStandIn.notInstalled(from: huge).isEmpty)
}

@Test func `the not-installed stand-in counts the limit in bytes, not characters`() {
    // Three bytes each, so the value is over the limit in bytes and under it in characters.
    let wide = String(repeating: "\u{2026}", count: 43) + ","
    let raw = wide + TerminalApp.iTerm2.rawValue

    #expect(raw.count < InstalledStandIn.maximumLength)
    #expect(raw.utf8.count > InstalledStandIn.maximumLength)
    #expect(InstalledStandIn.notInstalled(from: raw).isEmpty)
}
