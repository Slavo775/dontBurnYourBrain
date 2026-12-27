@testable import DontBurnCore
import Foundation
import Testing

// Card #259: an install keeps no copy of a settings file, which can hold
// tokens, only digests and the text of its hooks. The copies an older
// version kept are taken out.

/// A settings file with a made-up token in `env` and a hook of another app.
private let secretSettings = SettingsSample.lines(
    "{", "  \"env\": {", "    \"ACME_TOKEN\": \"made-up-token-0001\"", "  },", "  \"model\": \"opus\",",
    "  \"hooks\": {", "    \"Stop\": [", "      {", "        \"hooks\": [", "          {",
    "            \"type\": \"command\",", "            \"command\": \"~/bin/acme-notify\"", "          }",
    "        ]", "      }", "    ]", "  }", "}",
)

/// Everything in the app's own folder for `desk`, as text.
private func kept(_ desk: HookDesk) throws -> String {
    try desk.records.map { try SettingsSample.text(desk.read(desk.folder.path("support/HookInstalls/\($0)"))) }
        .joined(separator: "\n")
}

/// Puts `desk`'s one install back into the shape an older version kept: a
/// record without what the file held, and `original` beside it. Returns the record's id.
@discardableResult
private func makeOlder(_ desk: HookDesk, original: Data) throws -> String {
    var (name, record) = try onlyRecord(desk)
    record.original = nil
    let folder = desk.folder.url.appending(path: "support/HookInstalls")
    try JSONEncoder().encode(record).write(to: folder.appending(path: name))
    let id = String(name.dropLast(".json".count))
    try original.write(to: folder.appending(path: "\(id).backup"))
    return id
}

@Test func `an install keeps the hooks the file had and no other value of it`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: secretSettings)

        try desk.install(file)
        let kept = try kept(desk)
        let original = try #require(try onlyRecord(desk).record.original)

        #expect(desk.records.count == 1)
        #expect(!kept.contains("made-up-token-0001"))
        #expect(!kept.contains("ACME_TOKEN"))
        #expect(!kept.contains("opus"))
        #expect(original.hooks?.contains("~/bin/acme-notify") == true)
        #expect(original.isIdentical(to: secretSettings))
        #expect(original.keys?.map(\.name) == ["env", "model", "hooks"])
        #expect(try desk.installer.uninstall(settingsFile: file).isIdentical)
        #expect(desk.records.isEmpty)
        #expect(try desk.read(file) == secretSettings)
    }
}

@Test func `one byte more is not identical, and another formatting differs in no key`() {
    let original = HookOriginal(secretSettings)
    let spaced = secretSettings + Data("\n".utf8)

    #expect(original.isIdentical(to: secretSettings))
    #expect(!original.isIdentical(to: spaced))
    #expect(original.differingKeys(in: spaced) == [])
    #expect(original.digest.count == 64)
    // The digest of no bytes at all, as every SHA-256 gives it.
    #expect(HookOriginal(Data()).digest == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    #expect(HookOriginal(Data()).hooks == nil)
}

@Test func `uninstalling an install of an older version compares with its copy and takes the copy out`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: secretSettings)
        try desk.install(file)
        try makeOlder(desk, original: secretSettings)
        try #require(try kept(desk).contains("made-up-token-0001"))

        let result = try desk.installer.uninstall(settingsFile: file)

        #expect(result.isIdentical)
        #expect(result.differingKeys.isEmpty)
        #expect(desk.records.isEmpty)
        #expect(try desk.read(file) == secretSettings)
    }
}

@Test func `an install into another profile takes every copy out and keeps what each one told`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: secretSettings)
        try desk.install(file)
        let id = try makeOlder(desk, original: secretSettings)
        // Kept after an uninstall whose file differed, so with no record.
        let left = temporary.url.appending(path: "support/HookInstalls/\(UUID().uuidString).backup")
        try secretSettings.write(to: left)
        let other = try desk.profile(".claude-globex", settings: SettingsSample.otherHook)

        try desk.install(other)

        #expect(desk.records.count == 2)
        #expect(desk.records.allSatisfy { $0.hasSuffix(".json") })
        #expect(desk.records.contains("\(id).json"))
        #expect(try !kept(desk).contains("made-up-token-0001"))
        #expect(desk.installer.status(ofSettingsFile: file) == .installed)
        let changed = try SettingsSample.setting("model", to: .string("sonnet"), in: desk.read(file))
        try changed.write(to: URL(filePath: file))
        #expect(try desk.installer.uninstall(settingsFile: file).differingKeys == ["model"])
    }
}

@Test func `an older install whose copy is gone uninstalls and can only say the file differs`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: secretSettings)
        try desk.install(file)
        let id = try makeOlder(desk, original: secretSettings)
        try FileManager.default.removeItem(atPath: temporary.path("support/HookInstalls/\(id).backup"))

        let result = try desk.installer.uninstall(settingsFile: file)

        #expect(!result.isIdentical)
        #expect(result.differingKeys.isEmpty)
        #expect(try desk.read(file) == secretSettings)
        #expect(desk.records.isEmpty)
    }
}
