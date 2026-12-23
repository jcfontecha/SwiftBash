// swift-tools-version:6.2
import PackageDescription

// `swift build` runs with TARGET_OS_ANDROID=1 under
// skiptools/swift-android-action when cross-compiling for Android. A
// manifest `#if os(Android)` can't detect that — it reflects the HOST
// running the manifest, not the build target — so key off the env var,
// exactly as SwiftPorts' own Package.swift does.
let buildingForAndroid = Context.environment["TARGET_OS_ANDROID"] == "1"

// The SwiftPorts tools `registerSwiftPortsCommands()` installs. Only the two
// a text pipeline needs: the rest of the family (git, gh, sqlite3, the archive
// and compression sets) links libgit2, BoringSSL, zstd, xz and lz4, which an
// iOS app embedding the shell has no use for. SwiftPorts vends neither product
// on Android.
let swiftPortsCommandProducts: [Target.Dependency] = buildingForAndroid ? [] : [
    .product(name: "JqCommand", package: "SwiftPorts"),
    .product(name: "RgCommand", package: "SwiftPorts"),
    .product(name: "ShellCommandKit", package: "ShellKit"),
]

let products: [Product] = [
    .library(name: "BashSyntax", targets: ["BashSyntax"]),
    .library(name: "BashInterpreter", targets: ["BashInterpreter"]),
    .library(name: "BashCommandKit", targets: ["BashCommandKit"]),
    .executable(name: "swift-bash", targets: ["swift-bash"]),
]

let package = Package(
    name: "SwiftBash",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9),
    ],
    products: products,
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser",
                 from: "1.3.0"),
        // swift-crypto exposes the same API as CryptoKit and works on
        // Linux. On Apple platforms it transparently re-exports the
        // built-in CryptoKit, so importing `Crypto` is the
        // cross-platform spelling.
        .package(url: "https://github.com/apple/swift-crypto",
                 from: "3.0.0"),
        // ShellKit owns the virtualised runtime context: IO sinks,
        // Environment, Sandbox URL gate, NetworkConfig, ProcessTable,
        // HostInfo, BinCatalog, the Command protocol, and the
        // `Shell.current` TaskLocal. SwiftBash subclasses
        // `ShellKit.Shell` to add bash-specific state on top.
        //
        // All three Cocoanetics packages are required by VERSION, not
        // `branch: "main"`: SwiftPM refuses a version requirement on a
        // package whose own dependencies are branch-pinned, so this is
        // what lets SwiftBash itself be tagged (#89). They are 0.x, and
        // a 0.x minor may change API, so `.upToNextMinor` — the family
        // moves minors together. Moving to a new minor is an edit here
        // plus a `Package.resolved` update; `swift package update` only
        // walks patch releases within the pinned minor.
        .package(url: "https://github.com/Cocoanetics/ShellKit",
                 .upToNextMinor(from: "0.1.0")),
        // SwiftPorts has `jq` and `rg`, which read and write through
        // `Shell.current`, so they take part in pipes and redirection.
        .package(url: "https://github.com/Cocoanetics/SwiftPorts",
                 .upToNextMinor(from: "0.2.1")),
    ],
    targets: [
        // `<sys/xattr.h>` — the extended-attribute syscalls. Linux's
        // stock Swift Glibc module doesn't surface them; this
        // systemLibrary fills the gap. Header-only, no separate
        // library to link (xattr lives in libc itself).
        .systemLibrary(
            name: "CXattr",
            path: "Sources/CXattr"
        ),
        .target(
            name: "BashSyntax",
            path: "Sources/BashSyntax"
        ),
        .target(
            name: "BashInterpreter",
            dependencies: [
                "BashSyntax",
                .product(name: "ShellKit", package: "ShellKit"),
                // CXattr is only consumed by RealFileSystem on
                // non-Apple platforms. Conditional dep so Apple
                // builds don't pull the systemLibrary in (Apple
                // already gets the xattr functions via Darwin).
                // Android's NDK ships `<sys/xattr.h>` too, so the
                // same shim works there.
                .target(name: "CXattr",
                        condition: .when(platforms: [.linux, .android])),
            ],
            path: "Sources/BashInterpreter"
        ),
        .target(
            name: "BashCommandKit",
            dependencies: [
                "BashInterpreter",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Crypto", package: "swift-crypto"),
            ] + swiftPortsCommandProducts,
            path: "Sources/BashCommandKit"
        ),
        .executableTarget(
            name: "swift-bash",
            dependencies: [
                "BashSyntax",
                "BashInterpreter",
                "BashCommandKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Sources/swift-bash"
        ),
        .testTarget(
            name: "BashSyntaxTests",
            dependencies: ["BashSyntax"],
            path: "Tests/BashSyntaxTests"
        ),
        .testTarget(
            name: "BashInterpreterTests",
            dependencies: ["BashInterpreter"],
            path: "Tests/BashInterpreterTests"
        ),
        .testTarget(
            name: "BashCommandKitTests",
            dependencies: ["BashCommandKit"],
            path: "Tests/BashCommandKitTests"
        ),
        .testTarget(
            name: "SwiftBashTests",
            dependencies: ["swift-bash"],
            path: "Tests/SwiftBashTests"
        ),
    ]
)
