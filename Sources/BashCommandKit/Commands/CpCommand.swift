import ArgumentParser
import BashInterpreter
import Foundation

/// `cp [-rafnpv] [-t DIR] SOURCE... DEST` — copy files, or directories
/// with `-r`. A file already at the destination is replaced.
public struct CpCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "cp",
        abstract: "Copy files and directories."
    )

    @Argument(help: "Source paths followed by the destination.")
    public var paths: [String] = []

    @Flag(name: [.customShort("r"), .customLong("recursive"), .customShort("R")],
          help: "Recurse into directories.")
    public var recursive: Bool = false

    @Flag(name: .shortAndLong, help: "Copy directories and keep attributes, like -rp.")
    public var archive: Bool = false

    @Flag(name: .shortAndLong, help: "Replace existing files (the default).")
    public var force: Bool = false

    @Flag(name: [.customShort("n"), .customLong("no-clobber")], help: "Keep existing files.")
    public var noClobber: Bool = false

    @Flag(name: .customShort("p"), help: "Keep attributes.")
    public var preserve: Bool = false

    @Flag(name: .shortAndLong, help: "Name each file as it is copied.")
    public var verbose: Bool = false

    @Option(name: [.customShort("t"), .customLong("target-directory")], help: "Copy into this directory.")
    public var targetDirectory: String?

    public init() {}

    public mutating func execute() async throws -> ExitStatus {
        let transfer: FileTransfer
        do {
            transfer = try await FileTransfer(command: "cp", paths: paths, into: targetDirectory)
        } catch let failure as FileTransfer.Failure {
            return failure.report()
        }
        let shell = Shell.bashCurrent
        var status = ExitStatus.success
        for item in transfer.items {
            do {
                let kind = try await item.check(for: "cp")
                guard kind != .directory || recursive || archive else {
                    throw FileTransfer.Failure("cp: -r not specified; omitting directory '\(item.source)'")
                }
                if noClobber, try await shell.fileSystem.metadata(item.to) != nil { continue }
                try await copy(item.from, item.to)
                if verbose { shell.stdout("'\(item.source)' -> '\(item.destination)'\n") }
            } catch let failure as FileTransfer.Failure {
                status = failure.report()
            } catch {
                shell.stderr("cp: cannot copy '\(item.source)' to '\(item.destination)': \(error.shellReason)\n")
                status = .failure
            }
        }
        return status
    }

    /// Directories merge into one that is already there; a file's
    /// contents replace those of the file they land on.
    private func copy(_ from: String, _ to: String) async throws {
        let files = Shell.bashCurrent.fileSystem
        guard let existing = try await files.metadata(to) else {
            return try await files.copy(from: from, to: to)
        }
        guard try await files.metadata(from)?.kind == .directory else {
            return try await files.writeData(files.readData(from), to: to, append: false)
        }
        guard existing.kind == .directory else { throw FileSystemError.notADirectory(to) }
        for entry in try await files.list(from) {
            try Task.checkCancellation()
            try await copy(from + "/" + entry.name, to + "/" + entry.name)
        }
    }
}
