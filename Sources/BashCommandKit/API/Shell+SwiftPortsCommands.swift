import BashInterpreter

// SwiftPorts doesn't vend its ArgumentParser-backed commands on Android;
// Package.swift drops the products there too.
#if !os(Android)

import JqCommand
import RgCommand
import ShellCommandKit
import ShellKit

extension BashInterpreter.Shell {

    /// Install SwiftPorts' `jq` and `rg` as builtins, at their
    /// `BinCatalog` paths. Both read and write through
    /// ``ShellKit/Shell/current``, so pipes, redirections and `$(...)`
    /// work as for any other command.
    public func registerSwiftPortsCommands() {
        install(ShellKit.Shell.parsableCommand(Jq.self))
        install(ShellKit.Shell.parsableCommand(Rg.self))
    }
}

#endif // !os(Android)
