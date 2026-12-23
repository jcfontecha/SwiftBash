extension CLIOptionScanner {

    /// A command line split the way `getopt_long` splits it.
    struct Split {
        /// Each option by its letter, in order, with its value if it takes one.
        var options: [(letter: Character, value: String?)] = []
        var operands: [String] = []
    }

    struct Failure: Error {
        let message: String
    }

    /// Split `argv` into options and operands: bundles (`-rno`), values
    /// attached or apart (`-A3`, `-A 3`, `-nA3`, `--include=*.vml`,
    /// `--include '*.vml'`), options after operands, and `--`.
    ///
    /// - Parameters:
    ///   - flags: the letters that take no value.
    ///   - valued: the letters that take one.
    ///   - optional: the letters whose value counts only when attached,
    ///     as in `sed -i.bak`.
    ///   - longs: each long name's letter.
    static func split(_ argv: [String], flags: String, valued: String, optional: String = "",
                      longs: [String: Character]) throws -> Split {
        var split = Split()
        var index = 0
        while index < argv.count {
            let arg = argv[index]
            index += 1
            if arg == "--" {
                split.operands += argv[index...]
                break
            }
            guard arg.hasPrefix("-"), arg != "-" else {
                split.operands.append(arg)
                continue
            }
            func following() throws -> String {
                guard index < argv.count else {
                    throw Failure(message: "option requires an argument -- \(arg)")
                }
                index += 1
                return argv[index - 1]
            }
            if arg.hasPrefix("--") {
                let parts = arg.dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard let letter = longs[String(parts[0])] else {
                    throw Failure(message: "unrecognized option `\(arg)'")
                }
                let attached = parts.count > 1 ? String(parts[1]) : nil
                split.options.append((letter, try valued.contains(letter) ? attached ?? following() : attached))
                continue
            }
            var bundle = arg.dropFirst()
            while let letter = bundle.popFirst() {
                if valued.contains(letter) {
                    split.options.append((letter, bundle.isEmpty ? try following() : String(bundle)))
                    break
                }
                if optional.contains(letter) {
                    split.options.append((letter, bundle.isEmpty ? nil : String(bundle)))
                    break
                }
                guard flags.contains(letter) else {
                    throw Failure(message: "invalid option -- \(letter)")
                }
                split.options.append((letter, nil))
            }
        }
        return split
    }
}
