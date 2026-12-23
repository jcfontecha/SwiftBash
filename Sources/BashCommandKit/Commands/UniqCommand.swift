import ArgumentParser
import BashInterpreter
import Foundation

/// `uniq [-c] [INPUT [OUTPUT]]` — collapse runs of *adjacent* equal
/// lines.
///
/// With no INPUT, reads stdin. Note: `uniq` only deduplicates adjacent
/// lines — pre-sort with `sort -u` (or `sort | uniq`) for global
/// deduplication.
///
/// Supported flags:
/// - `-c` / `--count` — prefix each output line with its repeat count
/// - `-d` / `--repeated` — print only lines that repeat
/// - `-u` / `--unique` — print only lines that don't
///
/// Skipped (low usage in the call-frequency report): `-i`, `-f N`,
/// `-s N`, OUTPUT positional.
public struct UniqCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "uniq",
        abstract: "Filter adjacent duplicate lines."
    )

    @Argument(help: "Input file. Reads stdin if empty.")
    public var input: String?

    @Flag(name: [.customShort("c"), .customLong("count")],
          help: "Prefix each line with its repeat count.")
    public var count: Bool = false

    @Flag(name: [.customShort("d"), .customLong("repeated")],
          help: "Print only lines that repeat.")
    public var repeated: Bool = false

    @Flag(name: [.customShort("u"), .customLong("unique")],
          help: "Print only lines that don't repeat.")
    public var unique: Bool = false

    public init() {}

    public mutating func execute() async throws -> ExitStatus {
        var lines: [String] = []
        if let file = input {
            do {
                let data = try await Shell.bashCurrent.readDataAtPath(file)
                // Input may be arbitrary bytes; tolerate non-UTF-8.
                // swiftlint:disable:next optional_data_string_conversion
                let text = String(decoding: data, as: UTF8.self)
                lines = SortCommand.splitLines(text)
            } catch {
                Shell.bashCurrent.stderr("uniq: \(file): \(error.shellReason)\n")
                return .failure
            }
        } else {
            for await line in Shell.bashCurrent.stdin.lines { lines.append(line) }
        }

        var index = 0
        while index < lines.count {
            var run = 1
            while index + run < lines.count, lines[index + run] == lines[index] {
                run += 1
            }
            if (repeated && run == 1) || (unique && run > 1) {
                index += run
                continue
            }
            if count {
                // Match BSD `uniq -c`: 4-char right-aligned count, one
                // space, then the line.
                Shell.bashCurrent.stdout(String(format: "%7d %@\n",
                                    run, lines[index] as NSString))
            } else {
                Shell.bashCurrent.stdout(lines[index] + "\n")
            }
            index += run
        }
        return .success
    }
}
