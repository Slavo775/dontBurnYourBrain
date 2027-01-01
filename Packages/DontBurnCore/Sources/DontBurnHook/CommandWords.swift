/// The arguments of a command of the hook tool that takes words, taken
/// apart: the words, and `--target` with its name, which may stand anywhere.
struct CommandWords {
    /// What is not an option, in order.
    private(set) var words: [String] = []
    /// `--target` and its name, or nothing, as ``HookTarget/init(arguments:environment:)`` takes them.
    private(set) var target: [String] = []

    /// `arguments` without the command's own name, or `nil` when one is an
    /// option other than one `--target` with a name.
    init?(_ arguments: some Sequence<String>) {
        var rest = arguments.makeIterator()
        while let argument = rest.next() {
            guard argument == "--target" else {
                guard !argument.hasPrefix("-") else { return nil }
                words.append(argument)
                continue
            }
            guard target.isEmpty, let name = rest.next() else { return nil }
            target = [argument, name]
        }
    }
}
