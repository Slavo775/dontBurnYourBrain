@testable import DontBurnCore
import Foundation
import Testing

// Card #213: the hook tool reads the branch checked out in an event's folder
// from the first line of git's HEAD, runs no command, and reads nothing that
// is not a small regular file. Each test makes a stand-in repository in a
// temporary folder that is removed afterwards.

private let checkoutHead = "ref: refs/heads/feat/ACM-412-checkout-redirect\n"

/// Writes `text` to `relative` inside `folder`, making its folders.
private func write(_ text: String, to relative: String, in folder: TemporaryFolder) throws {
    try folder.make((relative as NSString).deletingLastPathComponent)
    try Data(text.utf8).write(to: URL(filePath: folder.path(relative)))
}

/// The branch the hook tool reads for an event in `relative` inside `folder`.
private func branch(in folder: TemporaryFolder, at relative: String = "acme-web") throws -> String? {
    try GitBranch.name(inFolder: URL(filePath: folder.make(relative), directoryHint: .isDirectory))
}

// MARK: - Reading

@Test func `the branch is read from the repository's HEAD, in its folder and in any folder below`() throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "acme-web/.git/HEAD", in: folder)

        #expect(try branch(in: folder) == "feat/ACM-412-checkout-redirect")
        #expect(try branch(in: folder, at: "acme-web/Sources/Checkout") == "feat/ACM-412-checkout-redirect")
    }
}

@Test func `the nearest repository counts, as for a repository inside another`() throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "acme-web/.git/HEAD", in: folder)
        try write("ref: refs/heads/main\n", to: "acme-web/vendor/globex-kit/.git/HEAD", in: folder)

        #expect(try branch(in: folder, at: "acme-web/vendor/globex-kit/src") == "main")
    }
}

@Test(arguments: [
    "3f2a9c4e1b7d8a6f5e4c3b2a1f0e9d8c7b6a5f4e\n", "ref: refs/tags/v1.0\n", "ref: refs/heads/\n",
    "ref: refs/heads/feat/two words\n", "ref: refs/heads/feat/a..b\n", "", "\n",
])
func `a detached head, another ref, or a name git would refuse gives no branch`(head: String) throws {
    try withTemporaryFolder { folder in
        try write(head, to: "acme-web/.git/HEAD", in: folder)

        #expect(try branch(in: folder) == nil)
    }
}

@Test func `a repository without HEAD, a folder in its place, or no repository gives no branch`() throws {
    try withTemporaryFolder { folder in
        #expect(try branch(in: folder) == nil)

        try folder.make("acme-web/.git")
        #expect(try branch(in: folder) == nil)

        try folder.make("acme-web/.git/HEAD")
        #expect(try branch(in: folder) == nil)
    }
}

@Test func `a repository found without a readable HEAD stops the search, so an outer one is not read`() throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "acme-web/.git/HEAD", in: folder)
        try folder.make("acme-web/vendor/globex-kit/.git")

        #expect(try branch(in: folder, at: "acme-web/vendor/globex-kit") == nil)
    }
}

@Test func `only the first line counts, and the file may end without a new line`() throws {
    try withTemporaryFolder { folder in
        try write("ref: refs/heads/main\nref: refs/heads/feat/other\n", to: "acme-web/.git/HEAD", in: folder)
        try write("ref: refs/heads/develop", to: "globex-data/.git/HEAD", in: folder)

        #expect(try branch(in: folder) == "main")
        #expect(try branch(in: folder, at: "globex-data") == "develop")
    }
}

@Test func `a linked worktree's git file is followed, with a relative or an absolute gitdir`() throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "acme-web/.git/worktrees/checkout/HEAD", in: folder)
        try write("gitdir: ../acme-web/.git/worktrees/checkout\n", to: "relative/.git", in: folder)
        let absolute = folder.path("acme-web/.git/worktrees/checkout")
        try write("gitdir: \(absolute)\n", to: "absolute/.git", in: folder)

        #expect(try branch(in: folder, at: "relative/Sources") == "feat/ACM-412-checkout-redirect")
        #expect(try branch(in: folder, at: "absolute") == "feat/ACM-412-checkout-redirect")
    }
}

@Test(arguments: ["gitdir: \n", "gitdir:../acme-web/.git\n", "../acme-web/.git\n", "", "gitdir: ../missing\n"])
func `a git file without a gitdir that leads to a HEAD gives no branch`(file: String) throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "acme-web/.git/HEAD", in: folder)
        try write(file, to: "linked/.git", in: folder)

        #expect(try branch(in: folder, at: "linked") == nil)
    }
}

@Test func `a HEAD of exactly 2048 bytes is read, one byte more is not`() throws {
    try withTemporaryFolder { folder in
        let padding = String(repeating: "x", count: GitBranch.maximumReadSize - checkoutHead.utf8.count)
        try write(checkoutHead + padding, to: "acme-web/.git/HEAD", in: folder)
        #expect(try branch(in: folder) == "feat/ACM-412-checkout-redirect")

        try write(checkoutHead + padding + "x", to: "acme-web/.git/HEAD", in: folder)
        #expect(try branch(in: folder) == nil)
    }
}

@Test func `a link in HEAD's place is not followed`() throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "elsewhere/HEAD", in: folder)
        try folder.make("acme-web/.git")
        try FileManager.default.createSymbolicLink(
            atPath: folder.path("acme-web/.git/HEAD"), withDestinationPath: folder.path("elsewhere/HEAD"),
        )

        #expect(try branch(in: folder) == nil)
    }
}

@Test(.timeLimit(.minutes(1)))
func `a pipe in HEAD's place gives no branch, and the read does not wait for a writer`() throws {
    try withTemporaryFolder { folder in
        try folder.make("acme-web/.git")
        try #require(mkfifo(folder.path("acme-web/.git/HEAD"), 0o600) == 0)

        #expect(try branch(in: folder) == nil)
    }
}

@Test func `the search goes up at most 32 folders, the event's own included`() throws {
    try withTemporaryFolder { folder in
        try write(checkoutHead, to: "acme-web/.git/HEAD", in: folder)
        let levels = (1 ..< GitBranch.maximumLevels).map { "level\($0)" }

        #expect(try branch(in: folder, at: "acme-web/" + levels.joined(separator: "/")) != nil)
        #expect(try branch(in: folder, at: "acme-web/" + (levels + ["deeper"]).joined(separator: "/")) == nil)
    }
}

@Test func `an address that is not a file path gives no branch`() throws {
    #expect(try GitBranch.name(inFolder: #require(URL(string: "https://acme.example/acme-web"))) == nil)
}

// MARK: - The name

@Test(arguments: [
    "feat/ACM-412-checkout-redirect", "main", "a", "fix/GLX-88_order_history", "release/v1.2",
    String(repeating: "a", count: GitBranch.maximumLength),
])
func `a branch name git allows is kept as it is`(name: String) {
    #expect(GitBranch.checked(name) == name)
}

@Test(arguments: [
    "", String(repeating: "a", count: GitBranch.maximumLength + 1),
    String(repeating: "\u{E9}", count: 128), "feat/two words", "feat\tx", "feat\nx", "feat\u{00A0}x",
    "a..b", "a~1", "a^", "a:b", "a?", "a*", "a[b", "a\\b", "feat/\u{202E}x", "feat\u{0}x", "feat\u{7F}x",
])
func `a branch name that is empty, longer than 255 bytes, or holds what git refuses is dropped`(name: String) {
    #expect(GitBranch.checked(name) == nil)
}

// MARK: - The summary

@Test(arguments: [
    ("feat/ACM-412-checkout-redirect", "checkout redirect"),
    ("feat/checkout-redirect", "checkout redirect"),
    ("213-agent-time", "agent time"),
    ("fix/GLX-88_order_history", "order history"),
    ("checkout-redirect", "checkout redirect"),
    ("acme/feat/ACM-412--checkout_redirect", "checkout redirect"),
    ("fix/2fa-login", "2fa login"),
] as [(String, String)])
func `a branch's summary is its last part, without a leading key or number, with - and _ as spaces`(
    branch: String, summary: String,
) {
    #expect(GitBranch.summary(of: branch) == summary)
}

@Test(arguments: ["main", "master", "develop", "trunk", "feat/ACM-412", "213", "feat/412-", "feat/--"])
func `a main line, or a branch that is only a key or a number, gives no summary`(branch: String) {
    #expect(GitBranch.summary(of: branch) == nil)
}
