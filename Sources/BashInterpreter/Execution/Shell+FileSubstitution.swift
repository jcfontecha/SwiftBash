import BashSyntax

extension Shell {

    /// Run a command inside `$(…)`. `$(< file)` has no command: bash
    /// reads the file, as `$(cat file)` would.
    func executeSubstituted(_ node: Node) async throws -> ExitStatus {
        guard case .command(let parts) = node.kind, parts.count == 1,
              case .redirect(nil, "<", _, _) = parts[0].kind else {
            return try await execute(node)
        }
        do {
            let restore = try await applyRedirects(parts)
            stdout.write(await stdin.readAllData())
            restore()
            return .success
        } catch let error as FileSystemError {
            return reportRedirectFailure(error)
        }
    }
}
