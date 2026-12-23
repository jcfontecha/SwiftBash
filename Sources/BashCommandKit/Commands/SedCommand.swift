import ArgumentParser
import BashInterpreter
import Foundation

/// `sed [OPTIONS] {script} [FILE...]` — full GNU-flavoured stream editor.
///
/// Implements the entire sed command grammar: substitute (`s/PAT/REP/g`
/// with `i` `p` `w` `n-th` flags), text commands (`a`/`i`/`c` with
/// `\<NL>text` continuation), hold/exchange (`h`/`H`/`g`/`G`/`x`),
/// branches (`b`/`t`/`T` with labels), groups (`{ … }`), multi-line
/// (`n`/`N`/`P`/`D`), addresses (line, `$`, regex, `first~step`,
/// `,+N` relative offsets, ranges, negation `!`), transliteration
/// (`y/src/dst/`), reads/writes (`r`/`R`/`w`/`W`), and the
/// `=`/`l`/`F`/`v`/`q`/`Q`/`z` family.
///
/// Regex flavour follows POSIX BRE by default (with `\+`, `\?`, `\(…\)`
/// special); pass `-E` / `-r` / `--regexp-extended` for ERE.
///
/// Options: `-n` (quiet), `-e PROGRAM` (repeatable), `-f FILE`,
/// `-i[SUFFIX]` (in-place, keeping a copy under SUFFIX; BSD's `-i ''`
/// works too), `-E`/`-r` (extended regex). The `e` substitute / command
/// flag (shell exec) is intentionally blocked.
public struct SedCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "sed",
        abstract: "Stream editor for filtering and transforming text."
    )

    @Argument(parsing: .captureForPassthrough,
              help: "OPTIONS, PROGRAM, FILE…")
    public var rawArgv: [String] = []

    public init() {}

    // `sed` execution combines script loading, file iteration, in-place
    // writeback, and stream pipelining. Splitting would scatter shared state.
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    public mutating func execute() async throws -> ExitStatus {
        if rawArgv.contains("--help") {
            Shell.bashCurrent.stdout("usage: sed [-nEr] [-i[SUFFIX]] [-e PROGRAM] [-f FILE] [PROGRAM] [FILE...]\n")
            return .success
        }
        let split: CLIOptionScanner.Split
        do {
            split = try CLIOptionScanner.split(rawArgv, flags: "nErsuz", valued: "ef", optional: "i", longs: [
                "quiet": "n", "silent": "n", "expression": "e", "file": "f", "in-place": "i",
                "regexp-extended": "E", "separate": "s", "unbuffered": "u", "null-data": "z"
            ])
        } catch let failure as CLIOptionScanner.Failure {
            Shell.bashCurrent.stderr("sed: \(failure.message)\n")
            return ExitStatus(2)
        }
        // Gather scripts and files.
        var scripts: [String] = []
        var files = split.operands
        var quiet = false
        var extendedFlag = false
        var inPlace = false
        var separator = "\n"
        var backupSuffix = ""
        for (letter, value) in split.options {
            switch letter {
            case "n": quiet = true
            case "z": separator = "\0"
            case "E", "r": extendedFlag = true
            case "e": scripts.append(value ?? "")
            case "f":
                let scriptFile = value ?? ""
                do {
                    let data = try await Shell.bashCurrent.readDataAtPath(scriptFile)
                    // sed scripts may legitimately be partial UTF-8 in binary contexts.
                    // swiftlint:disable:next optional_data_string_conversion
                    scripts.append(String(decoding: data, as: UTF8.self))
                } catch {
                    Shell.bashCurrent.stderr("sed: couldn't open file \(scriptFile): \(error.shellReason)\n")
                    return ExitStatus(2)
                }
            case "i":
                inPlace = true
                backupSuffix = value ?? ""
            default: break
            }
        }
        // BSD's `-i ''`: the empty suffix is an argument of its own.
        if inPlace, files.first?.isEmpty == true { files.removeFirst() }
        if scripts.isEmpty {
            guard !files.isEmpty else {
                Shell.bashCurrent.stderr("sed: missing program\n")
                return ExitStatus(2)
            }
            scripts = [files.removeFirst()]
        }

        let parsed: SedParser.ParseResult
        do {
            parsed = try SedParser.parse(scripts: scripts, extendedRegex: extendedFlag)
        } catch let err as SedScriptError {
            Shell.bashCurrent.stderr("sed: \(err.message)\n")
            return ExitStatus(2)
        }
        let effectiveSilent = quiet || parsed.silentMode

        if inPlace {
            if files.isEmpty {
                Shell.bashCurrent.stderr("sed: -i requires file arguments\n")
                return ExitStatus(2)
            }
            for path in files {
                try Task.checkCancellation()
                if path == "-" { continue }
                do {
                    let data = try await Shell.bashCurrent.readDataAtPath(path)
                    // sed input may legitimately be partial UTF-8.
                    // swiftlint:disable:next optional_data_string_conversion
                    let text = String(decoding: data, as: UTF8.self)
                    let result = await runScript(parsed.commands, on: text,
                                                 filename: path,
                                                 silent: effectiveSilent, separator: separator)
                    if let err = result.errorMessage {
                        Shell.bashCurrent.stderr(err + "\n")
                        return ExitStatus(result.exitCode ?? 1)
                    }
                    if !backupSuffix.isEmpty {
                        try await Shell.bashCurrent.writeData(data, toPath: path + backupSuffix, append: false)
                    }
                    try await Shell.bashCurrent.writeData(Data(result.output.utf8),
                                              toPath: path, append: false)
                } catch {
                    Shell.bashCurrent.stderr("sed: \(path): \(error.shellReason)\n")
                    return .failure
                }
            }
            return .success
        }

        // Read inputs into a single buffer (sed processes a single
        // logical stream).
        var content = ""
        if files.isEmpty {
            content = await Shell.bashCurrent.stdin.readAllString()
        } else {
            var stdinConsumed = false
            for path in files {
                let chunk: String
                if path == "-" {
                    if stdinConsumed {
                        chunk = ""
                    } else {
                        chunk = await Shell.bashCurrent.stdin.readAllString()
                        stdinConsumed = true
                    }
                } else {
                    do {
                        let data = try await Shell.bashCurrent.readDataAtPath(path)
                        // sed input may legitimately be partial UTF-8.
                        // swiftlint:disable:next optional_data_string_conversion
                        chunk = String(decoding: data, as: UTF8.self)
                    } catch {
                        Shell.bashCurrent.stderr("sed: \(path): No such file or directory\n")
                        return ExitStatus(2)
                    }
                }
                if !content.isEmpty && !chunk.isEmpty && !content.hasSuffix("\n") {
                    content += "\n"
                }
                content += chunk
            }
        }
        let displayName: String? = files.count == 1 ? files[0] : nil
        let result = await runScript(parsed.commands, on: content,
                                     filename: displayName,
                                     silent: effectiveSilent, separator: separator)
        if let err = result.errorMessage {
            Shell.bashCurrent.stderr(err + "\n")
            return ExitStatus(result.exitCode ?? 1)
        }
        Shell.bashCurrent.stdout(result.output)
        return ExitStatus(result.exitCode ?? 0)
    }

    private func runScript(_ cmds: [SedCommandNode], on content: String,
                           filename: String?, silent: Bool, separator: String) async -> SedExecutor.RunResult {
        let inputEndsWithNewline = content.hasSuffix(separator)
        let lines = SedExecutor.splitLines(content, at: separator)
        let executor = SedExecutor(commands: cmds, silent: silent,
                                   filename: filename, separator: separator)
        // sed file reads are sync from the executor's POV; pre-load any
        // r/R targets that the script names. Walk the AST to collect
        // filenames, then async-read them up-front into a closure cache.
        var fileCache: [String: String] = [:]
        for path in collectReadTargets(cmds) {
            do {
                let data = try await Shell.bashCurrent.readDataAtPath(path)
                // sed `r` reads may legitimately be partial UTF-8.
                // swiftlint:disable:next optional_data_string_conversion
                fileCache[path] = String(decoding: data, as: UTF8.self)
            } catch {
                // Missing files yield empty input — matches sed semantics.
                fileCache[path] = ""
            }
        }
        let result = executor.run(lines: lines,
                                  inputEndsWithNewline: inputEndsWithNewline) { name in
            fileCache[name] ?? ""
        }
        // Flush any pending writes.
        for (path, content) in executor.pendingFileWrites {
            try? await Shell.bashCurrent.writeData(Data(content.utf8), toPath: path, append: false)
        }
        return result
    }

    private func collectReadTargets(_ cmds: [SedCommandNode]) -> Set<String> {
        var out = Set<String>()
        for cmd in cmds {
            switch cmd {
            case .readFile(_, let path), .readFileLine(_, let path):
                out.insert(path)
            case .group(_, let inner):
                out.formUnion(collectReadTargets(inner))
            default: break
            }
        }
        return out
    }
}
