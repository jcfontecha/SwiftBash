import Foundation

extension GrepCommand {

    /// Compiles the patterns once per command and answers what of each
    /// input line they match.
    struct LineMatcher: Sendable {
        private let invert: Bool
        private let regex: NSRegularExpression

        init(_ options: Options) throws {
            invert = options.invert
            var pattern = options.patterns.map { pattern in
                switch options.syntax {
                case .fixed: NSRegularExpression.escapedPattern(for: pattern)
                case .perl: pattern
                case .extended: SedRegex.normalizeForICU(pattern)
                case .basic: SedRegex.normalizeForICU(SedRegex.breToEre(pattern))
                }
            }.joined(separator: "|")
            // An empty pattern matches every line; the engine takes none.
            if pattern.isEmpty { pattern = "(?:)" }
            if options.wholeWord { pattern = "(?<!\\w)(?:\(pattern))(?!\\w)" }
            if options.wholeLine { pattern = "^(?:\(pattern))$" }
            do {
                regex = try NSRegularExpression(pattern: pattern, options: options.ignoreCase ? .caseInsensitive : [])
            } catch {
                throw CLIOptionScanner.Failure(message: "\(options.patterns.joined(separator: "\n")): invalid regular expression")
            }
        }

        func matches(_ line: String) -> Bool {
            let found = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
            return found != invert
        }

        /// The parts of `line` that match, for `-o`.
        func parts(of line: String) -> [String] {
            guard !invert else { return [] }
            let text = line as NSString
            return regex.matches(in: line, range: NSRange(location: 0, length: text.length))
                .filter { $0.range.length > 0 }
                .map { text.substring(with: $0.range) }
        }
    }

    // MARK: Helpers

    /// Fixed-capacity FIFO ring buffer used for `-B` before-context.
    /// Iterating `elements` walks oldest → newest.
    struct RingBuffer<T> {
        private var storage: [T] = []
        private let capacity: Int

        init(capacity: Int) {
            self.capacity = capacity
            storage.reserveCapacity(max(capacity, 0))
        }

        mutating func push(_ element: T) {
            guard capacity > 0 else { return }
            if storage.count == capacity { storage.removeFirst() }
            storage.append(element)
        }

        var elements: [T] { storage }
    }

    // MARK: Glob matching for --include
    //
    // Same fnmatch-style matcher used elsewhere in BashCommandKit; the
    // public `BashInterpreter.GlobMatcher` is internal to that target.

    static func globMatch(pattern: String, string: String) -> Bool {
        let patChars = Array(pattern)
        let strChars = Array(string)
        return globMatch(patChars, 0, strChars, 0)
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func globMatch(_ patChars: [Character], _ patStart: Int,
                                  _ strChars: [Character], _ strStart: Int) -> Bool {
        var patIdx = patStart
        var strIdx = strStart
        while patIdx < patChars.count {
            let char = patChars[patIdx]
            switch char {
            case "*":
                while patIdx < patChars.count, patChars[patIdx] == "*" { patIdx += 1 }
                if patIdx == patChars.count { return true }
                var probe = strIdx
                while probe <= strChars.count {
                    if globMatch(patChars, patIdx, strChars, probe) { return true }
                    probe += 1
                }
                return false
            case "?":
                if strIdx >= strChars.count { return false }
                patIdx += 1
                strIdx += 1
            case "\\":
                guard patIdx + 1 < patChars.count, strIdx < strChars.count,
                      patChars[patIdx + 1] == strChars[strIdx]
                else { return false }
                patIdx += 2
                strIdx += 1
            default:
                if strIdx >= strChars.count || strChars[strIdx] != char { return false }
                patIdx += 1
                strIdx += 1
            }
        }
        return strIdx == strChars.count
    }
}
