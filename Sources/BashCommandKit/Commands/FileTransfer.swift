import BashInterpreter
import Foundation

/// What `cp` and `mv` share: which file goes where, and the checks
/// both make before touching anything.
struct FileTransfer {

    struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }

        func report() -> ExitStatus {
            Shell.bashCurrent.stderr(message + "\n")
            return .failure
        }
    }

    struct Item {
        /// As typed, for messages.
        let source: String
        let destination: String
        /// Resolved.
        let from: String
        let to: String

        /// The kind of file at the source, which has to exist and not be
        /// the destination itself.
        func check(for command: String) async throws -> FileMetadata.Kind {
            let files = Shell.bashCurrent.fileSystem
            guard let meta = try await files.metadata(from) else {
                throw Failure("\(command): cannot stat '\(source)': No such file or directory")
            }
            if from == to {
                throw Failure("\(command): '\(source)' and '\(destination)' are the same file")
            }
            if meta.kind == .directory, to.hasPrefix(from + "/") {
                let verb = command == "cp" ? "copy" : "move"
                throw Failure("\(command): cannot \(verb) a directory, '\(source)', into itself, '\(destination)'")
            }
            return meta.kind
        }
    }

    let items: [Item]

    init(command: String, paths: [String], into directory: String?) async throws {
        let shell = Shell.bashCurrent
        guard let first = paths.first else { throw Failure("\(command): missing file operand") }
        guard let destination = directory ?? (paths.count > 1 ? paths.last : nil) else {
            throw Failure("\(command): missing destination file operand after '\(first)'")
        }
        let sources = directory == nil ? Array(paths.dropLast()) : paths
        let resolved = shell.resolvePath(destination)
        let isDirectory = try await shell.fileSystem.metadata(resolved)?.kind == .directory
        guard isDirectory || (sources.count == 1 && directory == nil) else {
            throw Failure("\(command): target '\(destination)': No such file or directory")
        }
        items = sources.map { source in
            let from = shell.resolvePath(source)
            // `cp -r dir/. other` copies what is in `dir`.
            let contents = source == "." || source.hasSuffix("/.") || source.hasSuffix("/..") || source == ".."
            guard isDirectory, !contents else {
                return Item(source: source, destination: destination, from: from, to: resolved)
            }
            let name = (from as NSString).lastPathComponent
            return Item(source: source,
                        destination: (destination as NSString).appendingPathComponent(name),
                        from: from,
                        to: (resolved as NSString).appendingPathComponent(name))
        }
    }
}
