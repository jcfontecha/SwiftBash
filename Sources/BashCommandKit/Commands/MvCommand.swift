import ArgumentParser
import BashInterpreter
import Foundation

/// `mv [-fnv] [-t DIR] SOURCE... DEST` — rename a file, or move files
/// into a directory. A file already at the destination is replaced.
public struct MvCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "mv",
        abstract: "Move or rename files."
    )

    @Argument(help: "Source paths followed by the destination.")
    public var paths: [String] = []

    @Flag(name: .shortAndLong, help: "Replace existing files (the default).")
    public var force: Bool = false

    @Flag(name: [.customShort("n"), .customLong("no-clobber")], help: "Keep existing files.")
    public var noClobber: Bool = false

    @Flag(name: .shortAndLong, help: "Name each file as it is moved.")
    public var verbose: Bool = false

    @Option(name: [.customShort("t"), .customLong("target-directory")], help: "Move into this directory.")
    public var targetDirectory: String?

    public init() {}

    public mutating func execute() async throws -> ExitStatus {
        let transfer: FileTransfer
        do {
            transfer = try await FileTransfer(command: "mv", paths: paths, into: targetDirectory)
        } catch let failure as FileTransfer.Failure {
            return failure.report()
        }
        let shell = Shell.bashCurrent
        var status = ExitStatus.success
        for item in transfer.items {
            do {
                let kind = try await item.check(for: "mv")
                if let existing = try await shell.fileSystem.metadata(item.to) {
                    if noClobber { continue }
                    guard (existing.kind == .directory) == (kind == .directory) else {
                        throw kind == .directory
                            ? FileSystemError.notADirectory(item.to) : FileSystemError.isADirectory(item.to)
                    }
                    try await replace(existing, with: item)
                } else {
                    try await shell.fileSystem.move(from: item.from, to: item.to)
                }
                if verbose { shell.stdout("renamed '\(item.source)' -> '\(item.destination)'\n") }
            } catch let failure as FileTransfer.Failure {
                status = failure.report()
            } catch {
                shell.stderr("mv: cannot move '\(item.source)' to '\(item.destination)': \(error.shellReason)\n")
                status = .failure
            }
        }
        return status
    }

    /// The old file steps aside until the new one is in place, so a
    /// failed move leaves it as it was.
    private func replace(_ existing: FileMetadata, with item: FileTransfer.Item) async throws {
        let files = Shell.bashCurrent.fileSystem
        if existing.kind == .directory {
            guard try await files.list(item.to).isEmpty else {
                throw FileTransfer.Failure(
                    "mv: cannot move '\(item.source)' to '\(item.destination)': Directory not empty")
            }
        }
        let aside = item.to + ".mv-\(UUID().uuidString)"
        try await files.move(from: item.to, to: aside)
        do {
            try await files.move(from: item.from, to: item.to)
        } catch {
            try await files.move(from: aside, to: item.to)
            throw error
        }
        try await files.remove(aside, recursive: true)
    }
}
