import ArgumentParser
import BashInterpreter

/// `env [-u NAME] [NAME=VALUE...] [COMMAND [ARG...]]` — run a command
/// with some variables changed; without one, print the environment,
/// one `NAME=VALUE` per line, sorted by name for reproducibility.
///
/// This is the shell-level `env`; it reflects the interpreter's
/// `Environment.variables` rather than the host process environment.
public struct EnvCommand: ParsableBashCommand {
    public static let configuration = CommandConfiguration(
        commandName: "env",
        abstract: "Run a command with a changed environment, or print it."
    )

    @Argument(parsing: .captureForPassthrough, help: "[-u NAME] [NAME=VALUE...] [COMMAND [ARG...]]")
    public var rawArgv: [String] = []

    public init() {}

    public mutating func execute() async throws -> ExitStatus {
        var rest = rawArgv[...]
        var removed: [String] = []
        while let option = rest.first, option.hasPrefix("-") {
            rest = rest.dropFirst()
            if option == "--" { break }
            guard option == "-u", let name = rest.popFirst() else {
                Shell.bashCurrent.stderr("env: unsupported option \(option)\n")
                return ExitStatus(125)
            }
            removed.append(name)
        }
        var line = removed.isEmpty ? "" : "unset " + removed.map(\.shellQuoted).joined(separator: " ") + "; "
        while let assignment = rest.first, let equals = assignment.firstIndex(of: "=") {
            let value = String(assignment[assignment.index(after: equals)...])
            line += "export \(assignment[..<equals])=\(value.shellQuoted); "
            rest = rest.dropFirst()
        }
        line += rest.isEmpty ? "env" : rest.map(\.shellQuoted).joined(separator: " ")
        guard line == "env" else {
            return try await Shell.bashCurrent.run("(\(line))")
        }
        for (key, value) in Shell.bashCurrent.environment.variables.sorted(by: { $0.key < $1.key }) {
            Shell.bashCurrent.stdout("\(key)=\(value)\n")
        }
        return .success
    }
}
