import Foundation

/// `pushd DIR`, `popd` and `dirs` — change directory and come back.
public struct DirectoryStackCommand: Command {
    public let name: String
    public init(name: String) { self.name = name }

    public func run(_ argv: [String]) async throws -> ExitStatus {
        let shell = Shell.bashCurrent
        let here = shell.environment.workingDirectory
        var stack = shell.dynamicVariables.directoryStack
        switch (name, argv.count) {
        case ("dirs", 1):
            break
        case ("pushd", 2) where !argv[1].hasPrefix("+") && !argv[1].hasPrefix("-"):
            let status = try await CdCommand().run(["cd", argv[1]])
            guard status == .success else { return status }
            stack.insert(here, at: 0)
        case ("pushd", 1), ("popd", 1):
            guard let target = stack.first else {
                shell.stderr(name == "pushd" ? "pushd: no other directory\n" : "popd: directory stack empty\n")
                return .failure
            }
            let status = try await CdCommand().run(["cd", target])
            guard status == .success else { return status }
            stack.removeFirst()
            if name == "pushd" { stack.insert(here, at: 0) }
        default:
            shell.stderr("\(name): \(argv[1]): not supported; use cd\n")
            return ExitStatus(2)
        }
        shell.dynamicVariables.directoryStack = stack
        shell.stdout(([shell.environment.workingDirectory] + stack).joined(separator: " ") + "\n")
        return .success
    }
}
