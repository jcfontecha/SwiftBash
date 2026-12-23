import BashInterpreter
import Foundation

extension GrepCommand {

    /// grep's command line, read.
    struct Options {
        enum Syntax { case basic, extended, perl, fixed }

        var syntax = Syntax.basic
        var patterns: [String] = []
        var files: [String] = []
        var invert = false
        var ignoreCase = false
        var wholeWord = false
        var wholeLine = false
        var lineNumber = false
        var onlyMatching = false
        var countOnly = false
        var filesWithMatches = false
        var filesWithoutMatch = false
        var quiet = false
        var recursive = false
        var binaryAsText = false
        var skipsBinary = false
        var showName: Bool?
        var maxCount = Int.max
        var after = 0
        var before = 0
        var include: [String] = []
        var exclude: [String] = []
        var excludeDirectories: [String] = []

        /// Letters of their own for the options that only have a long name.
        private static let longs: [String: Character] = [
            "extended-regexp": "E", "basic-regexp": "G", "fixed-strings": "F", "perl-regexp": "P",
            "regexp": "e", "file": "f", "invert-match": "v", "ignore-case": "i",
            "word-regexp": "w", "line-regexp": "x", "line-number": "n", "only-matching": "o",
            "count": "c", "files-with-matches": "l", "files-without-match": "L",
            "quiet": "q", "silent": "q", "no-messages": "s", "no-filename": "h", "with-filename": "H",
            "recursive": "r", "dereference-recursive": "R", "text": "a",
            "max-count": "m", "after-context": "A", "before-context": "B", "context": "C",
            "include": "+", "exclude": "!", "exclude-dir": "/", "color": "%", "colour": "%", "line-buffered": "u"
        ]

        // One case per option.
        // swiftlint:disable:next cyclomatic_complexity function_body_length
        init(_ argv: [String]) async throws {
            let split = try CLIOptionScanner.split(
                argv, flags: "EGFPviwxnoclLqshHrRaIUu%0123456789", valued: "efmABC+!/", longs: Self.longs)
            var digits = ""
            for (letter, value) in split.options {
                func number() throws -> Int {
                    guard let count = Int(value ?? ""), count >= 0 else {
                        throw CLIOptionScanner.Failure(message: "\(value ?? ""): invalid number")
                    }
                    return count
                }
                switch letter {
                case "E": syntax = .extended
                case "G": syntax = .basic
                case "F": syntax = .fixed
                case "P": syntax = .perl
                case "e": patterns += Self.lines(of: value ?? "")
                case "f":
                    let data = try await Shell.bashCurrent.readDataAtPath(value ?? "")
                    // swiftlint:disable:next optional_data_string_conversion
                    let text = String(decoding: data, as: UTF8.self)
                    patterns += Self.lines(of: text.hasSuffix("\n") ? String(text.dropLast()) : text)
                case "v": invert = true
                case "i": ignoreCase = true
                case "w": wholeWord = true
                case "x": wholeLine = true
                case "n": lineNumber = true
                case "o": onlyMatching = true
                case "c": countOnly = true
                case "l": filesWithMatches = true
                case "L": filesWithoutMatch = true
                case "q": quiet = true
                case "h": showName = false
                case "H": showName = true
                case "r", "R": recursive = true
                case "a": binaryAsText = true
                case "I": skipsBinary = true
                case "m": maxCount = try number()
                case "A": after = try number()
                case "B": before = try number()
                case "C": after = try number(); before = after
                case "+": include.append(value ?? "")
                case "!": exclude.append(value ?? "")
                case "/": excludeDirectories.append(value ?? "")
                case _ where letter.isNumber: digits.append(letter)
                default: break
                }
            }
            if let count = Int(digits) { after = count; before = count }
            files = split.operands
            if !split.options.contains(where: { $0.letter == "e" || $0.letter == "f" }) {
                guard !files.isEmpty else {
                    throw CLIOptionScanner.Failure(message: "no pattern given\n" + GrepCommand.usage)
                }
                patterns = Self.lines(of: files.removeFirst())
            }
        }

        /// Each line of a pattern is one of its own.
        private static func lines(of pattern: String) -> [String] {
            pattern.components(separatedBy: "\n")
        }
    }
}
