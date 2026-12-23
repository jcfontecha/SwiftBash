import Foundation

/// `readonly NAME[=VALUE]…` — set variables that can't change again.
/// `readonly -a` and `-A` mark arrays the same way.
public struct ReadonlyCommand: Command {
    public let name = "readonly"
    public init() {}

    public func run(_ argv: [String]) async throws -> ExitStatus {
        let shell = Shell.bashCurrent
        let arguments = argv.dropFirst().drop { $0.hasPrefix("-") }
        if arguments.isEmpty {
            for name in shell.dynamicVariables.readonly.sorted() {
                shell.stdout("declare -r \(name)=\"\(shell.environment[name] ?? "")\"\n")
            }
            return .success
        }
        var status = ExitStatus.success
        for argument in arguments {
            let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if parts.count > 1 {
                if shell.refuseReadonlyAssignment(parts[0]) {
                    status = .failure
                    continue
                }
                shell.environment[parts[0]] = parts[1]
            }
            shell.dynamicVariables.readonly.insert(parts[0])
        }
        return status
    }
}
