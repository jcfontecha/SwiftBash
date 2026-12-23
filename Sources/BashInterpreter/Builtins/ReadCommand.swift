import Foundation

/// `read [-r] [-p PROMPT] [VAR ...]` — read one line from stdin into
/// the named shell variables. With multiple variables, the line is
/// split on `$IFS` and the *last* variable receives the trailing
/// remainder. With no variables, the line is stored in `REPLY`.
///
/// Returns `.success` on a normal read, `.failure` (1) at EOF.
///
/// Supported options:
/// - `-r` — raw mode; backslashes don't escape the next character.
///   Without `-r`, `\` followed by any char yields just that char,
///   and `\<newline>` is a line-continuation.
/// - `-p PROMPT` — print PROMPT to stderr before reading. Mostly
///   useful for interactive prompts; safe in scripts too.
///
/// - `-a ARRAY` — store the words in an array.
/// - `-d ''` — read everything at once.
///
/// `-s`, `-e` and `-t` are accepted and change nothing. Out of scope:
/// `-n NCHARS` and other delimiters.
public struct ReadCommand: Command {
    public let name = "read"
    public init() {}

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    public func run(_ argv: [String]) async throws -> ExitStatus {
        var raw = false
        var prompt: String?
        var arrayName: String?
        var delimiter = "\n"
        var idx = 1

        options: while idx < argv.count, argv[idx].hasPrefix("-"), argv[idx] != "-" {
            var letters = argv[idx].dropFirst()
            idx += 1
            if letters == "-" { break }
            while let letter = letters.popFirst() {
                if letter == "r" { raw = true; continue }
                if letter == "s" || letter == "e" { continue }
                guard "padt".contains(letter) else {
                    Shell.bashCurrent.stderr("read: -\(letter): invalid option\n")
                    return ExitStatus(2)
                }
                // The value is the rest of the word, or the next one.
                let value: String
                if !letters.isEmpty {
                    value = String(letters)
                } else if idx < argv.count {
                    value = argv[idx]
                    idx += 1
                } else {
                    Shell.bashCurrent.stderr("read: -\(letter): option requires an argument\n")
                    return ExitStatus(2)
                }
                switch letter {
                case "p": prompt = value
                case "a": arrayName = value
                case "d": delimiter = value
                default: break
                }
                continue options
            }
        }

        if let prompt {
            Shell.bashCurrent.stderr(prompt)
        }

        // `read -r -d '' TEXT` takes all there is, and fails as bash
        // does because no null byte ends it.
        var ending = ExitStatus.success
        let line: String
        if delimiter == "\n" {
            guard let next = await readOneLine(raw: raw) else { return .failure }
            line = next
        } else {
            let rest = await Shell.bashCurrent.stdin.readAllString()
            guard delimiter.isEmpty, !rest.contains("\0") else {
                Shell.bashCurrent.stderr("""
                    read: -d: this shell reads only by line, or everything at once with -d ''. \
                    For a list of files use: find … | while IFS= read -r file\n
                    """)
                return ExitStatus(2)
            }
            line = rest
            ending = .failure
        }

        // `read -a NAME` overrides the variable list; bash splits the
        // line on $IFS into the array NAME and ignores extra positional
        // var names. A read-only target (`read UID`) fails, as in bash.
        if let arrayName {
            if Shell.bashCurrent.refuseReadonlyAssignment(arrayName) {
                return .failure
            }
            assignToArray(line, name: arrayName)
            return ending
        }

        let names = Array(argv[idx...])
        if names.isEmpty {
            Shell.bashCurrent.environment["REPLY"] = line
            return ending
        }
        // Names are assigned in order until a read-only one, which
        // fails the read and leaves the rest alone, as in bash.
        let fields = splitFields(line, count: names.count)
        for (fieldIdx, name) in names.enumerated() {
            if Shell.bashCurrent.refuseReadonlyAssignment(name) { return .failure }
            Shell.bashCurrent.environment[name] = fieldIdx < fields.count ? fields[fieldIdx] : ""
        }
        return ending
    }

    /// Split `line` on $IFS and store the fields in `name` as an
    /// indexed array, dense from index 0.
    private func assignToArray(_ line: String,
                               name: String) {
        let ifsChars: [Character] = {
            if let ifs = Shell.bashCurrent.environment["IFS"] { return Array(ifs) }
            return [" ", "\t", "\n"]
        }()
        let ifsSet = Set(ifsChars)
        let whitespace: Set<Character> = [" ", "\t", "\n"]
        let isIfsWhitespace = ifsChars.allSatisfy { whitespace.contains($0) }

        // For whitespace-only IFS, runs collapse and leading/trailing
        // whitespace is stripped (matches `read VAR1 VAR2 …`).
        var fields: [String] = []
        var current = ""
        var prevWasSep = isIfsWhitespace
        for char in line {
            if ifsSet.contains(char) {
                if isIfsWhitespace {
                    if !prevWasSep, !current.isEmpty {
                        fields.append(current); current = ""
                    }
                    prevWasSep = true
                } else {
                    fields.append(current); current = ""
                }
            } else {
                current.append(char); prevWasSep = false
            }
        }
        if !current.isEmpty { fields.append(current) }

        Shell.bashCurrent.environment.arrays[name] = BashArray(dense: fields)
        Shell.bashCurrent.environment.variables.removeValue(forKey: name)
    }

    /// Read one line from `Shell.bashCurrent.stdin`. With `raw: false`, processes
    /// `\<newline>` as line-continuation and `\<char>` as the literal
    /// char (matching bash without `-r`).
    private func readOneLine(raw: Bool) async -> String? {
        guard let first = await Shell.bashCurrent.stdin.readLine() else { return nil }
        if raw { return first }

        // Process backslash escapes. `\<newline>` joins lines.
        var buf = ""
        var line = first
        while true {
            var idx = line.startIndex
            while idx < line.endIndex {
                let char = line[idx]
                if char == "\\" {
                    let next = line.index(after: idx)
                    if next < line.endIndex {
                        buf.append(line[next])
                        idx = line.index(after: next)
                    } else {
                        // Trailing backslash — line continuation. Pull
                        // another line and append (no newline).
                        guard let cont = await Shell.bashCurrent.stdin.readLine() else {
                            return buf
                        }
                        line = cont
                        idx = line.startIndex
                        // Don't break — re-enter the inner loop.
                        // The outer-while will repeat too, but only
                        // once we hit endIndex.
                    }
                } else {
                    buf.append(char)
                    idx = line.index(after: idx)
                }
            }
            // Reached endIndex without a continuation? Done.
            return buf
        }
    }

    /// Split `line` on $IFS into the fields for `count` names. The
    /// last field soaks up the rest, including any embedded IFS chars —
    /// bash's "n-1 splits, last variable gets remainder" rule.
    private func splitFields(_ line: String, count: Int) -> [String] {
        let ifsChars: [Character] = {
            if let ifs = Shell.bashCurrent.environment["IFS"] {
                return Array(ifs)
            }
            return [" ", "\t", "\n"]
        }()
        let whitespace: Set<Character> = [" ", "\t", "\n"]
        let isIfsWhitespace = ifsChars.allSatisfy { whitespace.contains($0) }

        // Trim leading IFS whitespace (bash does this for the
        // pure-whitespace IFS case).
        var work = line
        if isIfsWhitespace {
            while let first = work.first, ifsChars.contains(first) {
                work.removeFirst()
            }
        }

        var fields: [String] = []
        var current = ""
        var idx = work.startIndex
        let ifsSet = Set(ifsChars)

        // Stop after producing count - 1 split-fields; the last
        // field gets everything remaining.
        let maxSplits = count - 1
        while idx < work.endIndex, fields.count < maxSplits {
            let char = work[idx]
            if ifsSet.contains(char) {
                fields.append(current)
                current = ""
                if isIfsWhitespace {
                    // Skip a run of whitespace IFS chars.
                    while idx < work.endIndex, ifsSet.contains(work[idx]) {
                        idx = work.index(after: idx)
                    }
                } else {
                    idx = work.index(after: idx)
                }
            } else {
                current.append(char)
                idx = work.index(after: idx)
            }
        }
        // The remainder (current accumulator + everything still
        // unconsumed) becomes the last field.
        var remainder = current + String(work[idx...])
        if isIfsWhitespace {
            while let last = remainder.last, ifsSet.contains(last) {
                remainder.removeLast()
            }
        }
        fields.append(remainder)
        return fields
    }
}
