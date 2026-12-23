import ArgumentParser
import BashInterpreter
import Foundation

/// `wc [-l|-w|-c|-m] [FILE...]` — count lines, words, bytes, or
/// characters of stdin or each named file.
///
/// With no flags, prints lines+words+bytes (matching `/usr/bin/wc`).
/// Multiple files emit a per-file row plus a `total` row. Columns are as
/// wide as GNU's: a lone count has no padding, so `$(wc -l < f)` is a
/// plain number.
public struct WcCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "wc",
        abstract: "Count lines, words, bytes, or characters."
    )

    @Flag(name: [.customShort("l"), .customLong("lines")], help: "Count newlines.")
    public var lines: Bool = false

    @Flag(name: [.customShort("w"), .customLong("words")], help: "Count whitespace-separated words.")
    public var words: Bool = false

    @Flag(name: [.customShort("c"), .customLong("bytes")], help: "Count bytes (UTF-8).")
    public var bytes: Bool = false

    @Flag(name: [.customShort("m"), .customLong("chars")], help: "Count characters (UTF-8 codepoints).")
    public var chars: Bool = false

    @Argument(help: "Files to count. When empty, reads stdin.")
    public var files: [String] = []

    public init() {}

    public mutating func execute() async throws -> ExitStatus {
        var rows: [(counts: Counts, label: String?)] = []
        var status = ExitStatus.success
        for path in files.isEmpty ? ["-"] : files {
            do {
                let data = path == "-"
                    ? await Shell.bashCurrent.stdin.readAllData()
                    : try await Shell.bashCurrent.readDataAtPath(path)
                rows.append((compute(data: data), files.isEmpty ? nil : path))
            } catch {
                Shell.bashCurrent.stderr("wc: \(path): \(error.shellReason)\n")
                status = .failure
            }
        }
        var total = Counts()
        for row in rows { total.add(row.counts) }
        if files.count > 1 { rows.append((total, "total")) }

        let columnCount = columns(of: total).count
        let width: Int
        if columnCount == 1, files.count <= 1 {
            width = 1
        } else if files.isEmpty || files.contains("-") {
            width = 7
        } else {
            width = String(total.bytes).count
        }
        for row in rows {
            let counts = columns(of: row.counts).map { count in
                let text = String(count)
                return String(repeating: " ", count: max(0, width - text.count)) + text
            }
            Shell.bashCurrent.stdout((counts + [row.label].compactMap { $0 }).joined(separator: " ") + "\n")
        }
        return status
    }

    /// The counts asked for, in `wc`'s order.
    private func columns(of counts: Counts) -> [Int] {
        guard lines || words || bytes || chars else { return [counts.lines, counts.words, counts.bytes] }
        return [(lines, counts.lines), (words, counts.words), (chars, counts.chars), (bytes, counts.bytes)]
            .filter(\.0).map(\.1)
    }

    private struct Counts {
        var lines = 0
        var words = 0
        var bytes = 0
        var chars = 0
        mutating func add(_ other: Counts) {
            lines += other.lines; words += other.words
            bytes += other.bytes; chars += other.chars
        }
    }

    private func compute(data: Data) -> Counts {
        // swiftlint:disable:next optional_data_string_conversion - wc accepts non-UTF-8 byte streams
        let text = String(decoding: data, as: UTF8.self)
        return Counts(
            lines: text.filter { $0 == "\n" }.count,
            words: text.split(whereSeparator: { $0.isWhitespace }).count,
            bytes: data.count,
            chars: text.count)
    }
}
