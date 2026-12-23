import ArgumentParser
import BashInterpreter
import Foundation

/// `grep [OPTIONS] PATTERN [FILE...]` — print lines matching PATTERN.
///
/// PATTERN is a basic regular expression, with GNU's `\|`, `\+`, `\?`,
/// `\<`, `\>`, `\w` and `\s`; `-E` reads an extended one, `-P` one of
/// ICU's (close to Perl's) and `-F` plain text. Options are read as
/// `getopt` reads them, so bundles, attached values (`-A3`), `-3` and
/// options after the files all work. Streams line-by-line so
/// `tail -f log | grep ERROR` works without buffering.
public struct GrepCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "grep",
        abstract: "Print lines matching a pattern."
    )

    @Argument(parsing: .captureForPassthrough,
              help: "OPTIONS, PATTERN, FILE…")
    public var rawArgv: [String] = []

    public init() {}

    static let usage = """
        usage: grep [-EFPivwxnocLlqshHraI] [-e PATTERN] [-f FILE] [-m N] [-A N] [-B N] [-C N | -N]
                    [--include=GLOB] [--exclude=GLOB] [--exclude-dir=GLOB] [PATTERN] [FILE...]

        """

    public mutating func execute() async throws -> ExitStatus {
        if rawArgv.contains("--help") {
            Shell.bashCurrent.stdout(Self.usage)
            return .success
        }
        let options: Options
        let matcher: LineMatcher
        do {
            options = try await Options(rawArgv)
            matcher = try LineMatcher(options)
        } catch let failure as CLIOptionScanner.Failure {
            Shell.bashCurrent.stderr("grep: \(failure.message)\n")
            return ExitStatus(2)
        } catch {
            Shell.bashCurrent.stderr("grep: \(error.localizedDescription)\n")
            return ExitStatus(2)
        }

        let (inputs, missed) = await collectSources(options)
        // GNU's rule: with several inputs or `-r`, unless `-h` or `-H` says.
        let showName = options.showName ?? (options.recursive || options.files.count > 1)

        var anyMatched = false
        for input in inputs {
            try Task.checkCancellation()
            if await searchOne(input: input, matcher: matcher, options: options, showName: showName) {
                anyMatched = true
                if options.quiet { break }
            }
        }
        // A file that couldn't be read counts, unless `-q` found its match.
        if missed, !(options.quiet && anyMatched) { return ExitStatus(2) }
        return anyMatched ? .success : .failure
    }

    // MARK: Source collection

    private struct Source {
        var displayName: String
        var input: InputSource
    }

    /// Resolve the FILE arguments into a flat list of `Source`s,
    /// recursing into directories when `-r`. Errors are written to stderr
    /// as they're found; `missed` says whether there was one.
    private func collectSources(_ options: Options) async -> (sources: [Source], missed: Bool) {
        let stdin = Source(displayName: "(standard input)",
                           input: Shell.bashCurrent.stdin)
        if options.files.isEmpty {
            return options.recursive
                ? (await walkDirectory(displayPath: "", absolutePath: Shell.bashCurrent.resolvePath("."), options), false)
                : ([stdin], false)
        }

        var out: [Source] = []
        var missed = false
        for file in options.files {
            if file == "-" { out.append(stdin); continue }
            let resolved = Shell.bashCurrent.resolvePath(file)
            let meta: FileMetadata?
            do {
                meta = try await Shell.bashCurrent.metadataAtPath(file)
            } catch {
                Shell.bashCurrent.stderr("grep: \(file): \(error.shellReason)\n")
                missed = true
                continue
            }
            guard let meta else {
                Shell.bashCurrent.stderr("grep: \(file): No such file or directory\n")
                missed = true
                continue
            }
            if meta.kind == .directory {
                if !options.recursive {
                    Shell.bashCurrent.stderr("grep: \(file): Is a directory\n")
                    missed = true
                    continue
                }
                let walked = await walkDirectory(displayPath: file,
                                                 absolutePath: resolved, options)
                out.append(contentsOf: walked)
            } else if let source = await openFile(displayPath: file,
                                                  absolutePath: resolved) {
                out.append(source)
            }
        }
        return (out, missed)
    }

    private func walkDirectory(displayPath: String,
                               absolutePath: String,
                               _ options: Options) async -> [Source] {
        var result: [Source] = []
        let entries: [String]
        do {
            entries = try await Shell.bashCurrent.fileSystem
                .list(absolutePath).map(\.name)
        } catch {
            Shell.bashCurrent.stderr("grep: \(displayPath): \(error.shellReason)\n")
            return []
        }
        for name in entries.sorted() {
            let childAbs = (absolutePath as NSString)
                .appendingPathComponent(name)
            let childDisplay = (displayPath as NSString)
                .appendingPathComponent(name)
            let meta = try? await Shell.bashCurrent.fileSystem.metadata(childAbs)
            guard let meta else { continue }
            func isNamed(by globs: [String]) -> Bool {
                globs.contains { Self.globMatch(pattern: $0, string: name) }
            }
            if meta.kind == .directory {
                if isNamed(by: options.excludeDirectories) { continue }
                let nested = await walkDirectory(displayPath: childDisplay,
                                                 absolutePath: childAbs, options)
                result.append(contentsOf: nested)
            } else {
                if !options.include.isEmpty, !isNamed(by: options.include) { continue }
                if isNamed(by: options.exclude) { continue }
                if let source = await openFile(displayPath: childDisplay,
                                               absolutePath: childAbs) {
                    result.append(source)
                }
            }
        }
        return result
    }

    private func openFile(displayPath: String,
                          absolutePath: String) async -> Source? {
        do {
            let stream = try await Shell.bashCurrent.openInputPath(absolutePath)
            return Source(displayName: displayPath, input: stream)
        } catch {
            Shell.bashCurrent.stderr("grep: \(displayPath): \(error.shellReason)\n")
            return nil
        }
    }

    // MARK: Per-source search

    // Run the matcher against one source, emitting what `options` ask for.
    // Returns true if at least one line matched (with `-L`, if none did).
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func searchOne(input: Source,
                           matcher: LineMatcher,
                           options: Options,
                           showName: Bool) async -> Bool {
        let shell = Shell.bashCurrent
        let printsLines = !options.countOnly && !options.quiet
            && !options.filesWithMatches && !options.filesWithoutMatch
        let needsContext = printsLines && !options.onlyMatching && (options.before > 0 || options.after > 0)
        var beforeBuf = RingBuffer<(Int, String)>(capacity: needsContext ? options.before : 0)
        var afterRemaining = 0
        var lastEmittedLine = 0
        var matchCount = 0
        var isBinary = false

        /// `:` follows the name and number of a match, `-` those of context.
        func emit(_ lineNum: Int, _ line: String, isMatch: Bool) {
            let sep = isMatch ? ":" : "-"
            shell.stdout((showName ? input.displayName + sep : "")
                + (options.lineNumber ? "\(lineNum)\(sep)" : "") + line + "\n")
        }

        var lineNum = 0
        for await line in input.input.lines {
            lineNum += 1
            // After the last match `-m` allows, only its context is left.
            if matchCount == options.maxCount {
                guard afterRemaining > 0 else { break }
                emit(lineNum, line, isMatch: false)
                afterRemaining -= 1
                continue
            }
            if !options.binaryAsText, !isBinary, line.utf8.contains(0) {
                isBinary = true
                if options.skipsBinary { return false }
            }
            guard matcher.matches(line) else {
                if afterRemaining > 0 {
                    emit(lineNum, line, isMatch: false)
                    lastEmittedLine = lineNum
                    afterRemaining -= 1
                }
                beforeBuf.push((lineNum, line))
                continue
            }

            matchCount += 1
            if options.quiet { return true }
            if options.filesWithoutMatch { return false }
            if options.filesWithMatches {
                shell.stdout(input.displayName + "\n")
                return true
            }
            if printsLines {
                if isBinary {
                    shell.stdout("Binary file \(input.displayName) matches\n")
                    return true
                }
                // Separator between non-contiguous context groups.
                if needsContext, lastEmittedLine > 0,
                   lineNum - options.before > lastEmittedLine + 1 {
                    shell.stdout("--\n")
                }
                for (number, context) in beforeBuf.elements where number > lastEmittedLine {
                    emit(number, context, isMatch: false)
                }
                if options.onlyMatching {
                    for part in matcher.parts(of: line) { emit(lineNum, part, isMatch: true) }
                } else {
                    emit(lineNum, line, isMatch: true)
                }
                lastEmittedLine = lineNum
                if needsContext { afterRemaining = options.after }
            }
            beforeBuf.push((lineNum, line))
        }

        if options.filesWithoutMatch {
            shell.stdout(input.displayName + "\n")
            return true
        }
        if options.countOnly {
            // GNU prints `0` per file even with no matches.
            shell.stdout((showName ? input.displayName + ":" : "") + "\(matchCount)\n")
        }
        return matchCount > 0
    }
}
