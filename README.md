<p align="center">
  <img src="Docs/SwiftBash.jpg" alt="SwiftBash — a Bash interpreter written in Swift" width="100%">
</p>

# SwiftBash

A pure-Swift, sandboxed bash interpreter that drops into any Mac or
iOS binary. No `Process`, no `fork`, no `exec` — every command is a
registered Swift type, every byte streams through async channels, and
every host-touching axis (filesystem, network, processes, identity)
is virtualised by default.

**The goal:** be the local code interpreter for an LLM agent. Hand
the agent a workspace folder, hand it the network endpoints it's
allowed to call, and let it write and run bash scripts that
manipulate files, parse data, and fetch documents — all without ever
touching anything outside its sandbox. Same shell runs equally well
on a server, a Mac CLI tool, an iOS App Sandbox extension, or a
Swift Playground.

```swift
import BashInterpreter
import BashCommandKit

let shell = Shell()                    // sandbox-by-default identity
shell.registerStandardCommands()       // ls, cat, grep, sed, find, …

try await shell.run("""
    for f in *.txt; do
      echo "$(basename "$f" .txt): $(wc -l < "$f") lines"
    done | sort -k2 -n
    """)
```

## This fork

`slate` is [Cocoanetics/SwiftBash](https://github.com/Cocoanetics/SwiftBash) 0.1.0 with changes for one job: a shell
for an agent inside an iPhone app.

- **It runs in release builds.** Upstream's parser stops with an exclusive-access crash when it is optimized.
- **The text tools take what agents type.** `grep` reads basic regular expressions by default and has `-E -P -F -o -w -x
  -h -H -L -m -e -f`, `--include`/`--exclude` and attached or bundled options (`-A3`, `-rn`). `sed` has `-i.bak` and
  reads `{`, `\<`, `\|` and bracket expressions as sed does. `diff` numbers pure additions and deletions right. There is
  `$PIPESTATUS`, `BASH_REMATCH`, `[[ x =~ a([0-9])b ]]` and `*/`. `AgentCommandTests` compares 41 scripts with what
  `/bin/bash` printed.
- **File commands and scripts answer as GNU's do.** `cp` and `mv` replace the file they land on, messages name the path
  that was typed and never the host's, `wc -l < f` is a bare number, and there are `readonly`, `pushd`, `env NAME=x cmd`,
  `$(< file)`, `read -ra` and `./script.sh`. `GNUParityTests` holds 60 scripts with GNU's output.
- **A host can answer for commands that aren't there,** with bash's `command_not_found_handle`.
- **It is small.** Gone are the JavaScript and Swift script interpreters, and `git`, `gh`, `ssh-keygen`, `sqlite3`, `tar`
  and the compression tools, with the C libraries they bring. `jq` and `rg` stay.

## Products

| Product             | Status     | What it does                                                                |
|---------------------|------------|-----------------------------------------------------------------------------|
| **`BashSyntax`**       | Available  | Parse bash into a typed AST. Smart tokeniser for shell-aware splitting.    |
| **`BashInterpreter`**  | Available  | Execute the AST in-process. Streaming pipelines, full bash 4.x semantics.  |
| **`BashCommandKit`**   | Available  | Catalog of `ls`/`cat`/`grep`/`sed`/`find`/`curl`/… built on Swift Argument Parser. |
| **`swift-bash`** (CLI) | Available  | `exec` and `parse` subcommands; sandbox flags for confined execution. |

## Component docs

- **[BashSyntax](Docs/BashSyntax.md)** — AST model, parser, tokeniser,
  visitor protocol.
- **[BashInterpreter](Docs/BashInterpreter.md)** — execution model,
  streams, custom commands, built-ins, bash 4.x semantics.
- **[BashCommandKit](Docs/BashCommandKit.md)** — every shipped
  `ls`/`cat`/`grep`-style command + how to add your own typed ones.
- **[Sandboxing](Docs/Sandboxing.md)** — the four virtualisation axes
  (filesystem, network, processes, identity) and the `--sandbox` flag.
- **[Networking](Docs/Networking.md)** — `curl`, the URL allow-list,
  SSRF defenses.
- **[Virtual /bin and /usr/bin](Docs/VirtualBin.md)** — how `ls /bin`
  reflects the live command registry instead of the host's binaries.
- **[CLI](Docs/CLI.md)** — `swift-bash parse` and `swift-bash exec`,
  with examples.
- **[Bash version conformance](Docs/BashVersionConformance.md)** — every
  feature where SwiftBash diverges from macOS-shipped `/bin/bash 3.2`.

## Why pure Swift?

Because the runtime targets are places where you can't `fork`:

- **iOS apps** — any process spawn is blocked by App Sandbox.
- **macOS App Sandbox** — same constraint.
- **Swift Playgrounds** — pure interpreter only.
- **Server-side Swift** — embedding a shell shouldn't require pulling
  in a separate `bash` binary or worrying about `$PATH` differences.

Every command is a `Command` Swift type; pipelines are
`AsyncStream<Data>` channels; the FS is a `FileSystem` protocol you
swap implementations of. Nothing leaves the process unless an embedder
explicitly says "yes, run this network request" or "yes, surface my
real username."

## Sandbox-by-default in 30 seconds

A freshly-constructed `Shell()` already leaks nothing about the host:

```bash
$ echo 'whoami; hostname; ls /Users; cat /etc/passwd' \
    | swift-bash exec --sandbox /tmp/work /dev/stdin
user
sandbox
ls: /Users: No such file or directory
cat: /etc/passwd: No such file or directory
```

To opt in:

```swift
shell.hostInfo = .real()                                // real whoami
shell.networkConfig = NetworkConfig(                    // allow API calls
    allowedURLPrefixes: ["https://api.example.com/"])
shell.fileSystem = RealFileSystem()                     // real disk
```

Each axis is independent. Read [Sandboxing](Docs/Sandboxing.md) for
the threat model and the complete picture.

## What's virtual (and what that means)

SwiftBash is an interpreter, not a process host — so a few things behave
differently from a native shell. None of these are bugs:

- **Commands are in-process Swift builtins, not executables.** Reading
  `/bin/bash` or `/usr/bin/curl` yields a one-line marker, not a
  Mach-O/ELF — the binary doesn't exist; `ls /bin` reflects the live
  command registry. See [Virtual /bin and /usr/bin](Docs/VirtualBin.md).
- **Outbound network is denied by default** — `curl https://example.com`
  fails with `(7) Network access denied` until an embedder installs a
  `NetworkConfig` allow-list (`--allow-url …` on the CLI). See
  [Networking](Docs/Networking.md).
- **The filesystem is a chroot-style mount table.** `/` is the
  read-only sandbox root; the workspace (`/batch` under `--sandbox`,
  `/home` in document apps) is writable; `/tmp` is writable scratch on
  a per-instance dir under the host temp dir (removed when the script
  ends); everything else returns *No such file or directory*. `mount`
  prints the table.
- **Identity is synthetic by default** — `whoami` → `user`, `id` →
  `uid=1000(user) gid=1000(users)`, and `uname` a Darwin-flavoured
  kernel string over a generic Unix layout. `stat` / `ls -l` report
  this same virtual identity, never the host's ids; `hostInfo = .real()`
  opts in.
- **The process table is virtual** — `ps` / `pgrep` / `kill` see only
  this shell and its `&` background jobs, never host processes.
- **Most common GNU/BSD options work; gaps report on stderr.** One
  structural note: ArgumentParser-backed commands take the *separated*
  short-option form (`-l 64`), not the *attached* one (`-l64`) —
  commands that need the attached form scan their own argv.

See [Sandboxing](Docs/Sandboxing.md) for the full model.

## Install

Pin a commit of this fork's `slate` branch, then depend on the products you want:

```swift
.package(url: "https://github.com/jcfontecha/SwiftBash", revision: "<commit>"),
```

```swift
.target(name: "YourTarget", dependencies: [
    .product(name: "BashInterpreter", package: "SwiftBash"),
    .product(name: "BashCommandKit",  package: "SwiftBash"),
    // .product(name: "BashSyntax", package: "SwiftBash"),   // AST only
]),
```

## Toolchain

CI and development use **Swift 6.4** (Xcode 27.1 on macOS/iOS; Swift
6.4.2 on Linux, Windows and Android). That is the baseline the suite
is verified against, not a requirement for consumers: `Package.swift`
keeps `swift-tools-version: 6.2` as the minimum.

## License

MIT. See [LICENSE](LICENSE).
