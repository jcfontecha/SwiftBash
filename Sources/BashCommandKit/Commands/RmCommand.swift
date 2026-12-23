import ArgumentParser
import BashInterpreter

/// `rm [-rf] PATH...` — remove files, and with `-r`, directories too.
public struct RmCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "rm",
        abstract: "Remove files and directories."
    )

    @Argument(help: "Paths to remove.")
    public var paths: [String] = []

    @Flag(name: [.customShort("r"), .customLong("recursive"),
                 .customShort("R")],
          help: "Recurse into directories.")
    public var recursive: Bool = false

    @Flag(name: [.short, .long],
          help: "Ignore missing files and never prompt.")
    public var force: Bool = false

    @Flag(name: [.short, .long], help: "Name each path as it is removed.")
    public var verbose: Bool = false

    @Flag(name: .customShort("d"), help: "Remove empty directories.")
    public var emptyDirectories: Bool = false

    public init() {}

    public mutating func execute() async throws -> ExitStatus {
        if paths.isEmpty {
            if force { return .success }
            Shell.bashCurrent.stderr("rm: missing operand\n")
            return .failure
        }
        var hadError = false
        for path in paths {
            let resolved = Shell.bashCurrent.resolvePath(path)
            do {
                if !recursive, !emptyDirectories,
                   try await Shell.bashCurrent.fileSystem.metadata(resolved)?.kind == .directory {
                    throw FileSystemError.isADirectory(resolved)
                }
                try await Shell.bashCurrent.fileSystem.remove(resolved, recursive: recursive)
                if verbose { Shell.bashCurrent.stdout("removed '\(path)'\n") }
            } catch FileSystemError.notFound where force {
                continue
            } catch {
                Shell.bashCurrent.stderr("rm: cannot remove '\(path)': \(error.shellReason)\n")
                hadError = true
            }
        }
        return hadError ? .failure : .success
    }
}
