import Foundation

// The hook tool reads which branch a session's folder has checked out, so
// agent time without an issue can be kept under what the branch's name says.
// It reads the one line of `HEAD`, and of a linked worktree's `.git` file,
// never anything else from the repository, and runs no command. The app
// checks the name again when it decodes the event.

/// The branch a git working folder has checked out, as its `HEAD` names it,
/// and what the branch's name says about the work.
public enum GitBranch {
    /// The longest name taken, in bytes of UTF-8.
    public static let maximumLength = 255
    /// How many folders are searched for `.git`, the session's own first.
    package static let maximumLevels = 32
    /// The most bytes read from `HEAD` or from a `.git` file. A larger file names no branch.
    package static let maximumReadSize = 2048
    /// The names of a repository's main line, which say nothing about the work.
    package static let mainLines: Set = ["main", "master", "develop", "trunk"]

    /// The branch checked out in the repository that holds `folder`, an
    /// absolute file URL, or `nil` for none.
    ///
    /// Looks for `.git` in `folder` and in the folders above it, at most
    /// ``maximumLevels`` of them, and stops at the first. A `.git` folder
    /// gives its `HEAD`. A `.git` file, as a linked worktree has, gives the
    /// `HEAD` in the folder its `gitdir:` line names, relative to the file's
    /// folder unless it is absolute. `ref: refs/heads/<name>` gives `<name>`
    /// when ``checked(_:)`` takes it. A detached head, a missing or larger
    /// file, a link in place of `HEAD`, or anything else gives `nil`.
    public static func name(inFolder folder: URL) -> String? {
        let components = folder.standardizedFileURL.pathComponents
        guard folder.isFileURL, components.first == "/" else { return nil }
        let lowest = max(1, components.count - maximumLevels + 1)
        for count in stride(from: components.count, through: lowest, by: -1) {
            let path = NSString.path(withComponents: Array(components.prefix(count)) + [".git"])
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { continue }
            guard let gitFolder = isFolder.boolValue ? path : linkedFolder(in: path),
                  let head = firstLine(of: (gitFolder as NSString).appendingPathComponent("HEAD"))
            else { return nil }
            return head.hasPrefix(headPrefix) ? checked(String(head.dropFirst(headPrefix.count))) : nil
        }
        return nil
    }

    /// `name` when it may be a branch's name, or `nil`: 1 to
    /// ``maximumLength`` bytes of UTF-8, with no white space, no control or
    /// invisible character, none of `~^:?*[\`, and no `..`.
    public static func checked(_ name: String) -> String? {
        let refused = "~^:?*[\\".unicodeScalars
        guard (1 ... maximumLength).contains(name.utf8.count), !name.contains(".."),
              !name.unicodeScalars.contains(where: {
                  $0.properties.isWhitespace || IssueReport.isControl($0) || refused.contains($0)
              })
        else { return nil }
        return name
    }

    /// What `branch` says about the work, or `nil` when it says nothing.
    ///
    /// Only the part after its last `/` counts, such as `ACM-412-checkout-redirect`
    /// of `feat/ACM-412-checkout-redirect`. A leading issue key, letters and
    /// digits then `-` and a number, or a leading number, goes with the `-`
    /// or `_` after it, and the rest's `-` and `_` read as spaces, so that
    /// branch says "checkout redirect". ``mainLines`` say nothing, and
    /// neither does a part that is only a key, such as `feat/ACM-412`.
    ///
    /// ponytail: only a key at the start goes, and a word such as `fix-12`
    /// there reads as one. Card #214 finds the key in the branch itself.
    public static func summary(of branch: String) -> String? {
        guard !mainLines.contains(branch) else { return nil }
        var words = branch.split(separator: "/").last ?? ""
        if let key = words.prefixMatch(of: /(?:[A-Za-z][A-Za-z0-9]*-)?[0-9]+(?:[-_]+|$)/) {
            words = words[key.range.upperBound...]
        }
        let summary = words.split(whereSeparator: { $0 == "-" || $0 == "_" }).joined(separator: " ")
        return summary.isEmpty ? nil : summary
    }

    private static let headPrefix = "ref: refs/heads/"

    /// The folder a linked worktree's `.git` file at `path` names, or `nil`.
    private static func linkedFolder(in path: String) -> String? {
        let prefix = "gitdir: "
        guard let line = firstLine(of: path), line.hasPrefix(prefix), line.count > prefix.count else { return nil }
        let target = String(line.dropFirst(prefix.count))
        guard !target.hasPrefix("/") else { return (target as NSString).standardizingPath }
        let folder = (path as NSString).deletingLastPathComponent as NSString
        return (folder.appendingPathComponent(target) as NSString).standardizingPath
    }

    /// The first line of the regular file at `path`, without its line end,
    /// when the file holds at most ``maximumReadSize`` bytes of UTF-8, or `nil`.
    private static func firstLine(of path: String) -> String? {
        // Without blocking, so a pipe in a file's place never holds the hook, and without following a link.
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG,
              status.st_size <= off_t(maximumReadSize)
        else { return nil }
        var bytes = [UInt8](repeating: 0, count: maximumReadSize)
        let count = read(descriptor, &bytes, bytes.count)
        guard count > 0, let text = String(validating: bytes[..<count], as: UTF8.self) else { return nil }
        return text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)
    }
}
