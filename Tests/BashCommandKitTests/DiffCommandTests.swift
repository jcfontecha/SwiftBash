import Testing
import Foundation
@testable import BashInterpreter
@testable import BashCommandKit

@Suite(.timeLimit(.minutes(1))) struct DiffCommandTests {

    private func makeShell() throws -> (CapturingShell, String) {
        let base = NSTemporaryDirectory()
        let dir = (base as NSString)
            .appendingPathComponent("diff-\(UUID())")
        try FileManager.default.createDirectory(
            atPath: dir, withIntermediateDirectories: true)
        let cap = CapturingShell()
        cap.shell.registerStandardCommands()
        cap.shell.environment.workingDirectory = dir
        return (cap, dir)
    }

    private func cleanup(_ path: String) {
        try? FileManager.default.removeItem(atPath: path)
    }

    private func write(_ contents: String, to path: String, in dir: String) {
        let full = (dir as NSString).appendingPathComponent(path)
        try? contents.write(toFile: full, atomically: true, encoding: .utf8)
    }

    // MARK: diff

    @Test func diffIdenticalFilesIsSilentSuccess() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        write("a\nb\nc\n", to: "x", in: dir)
        write("a\nb\nc\n", to: "y", in: dir)
        let status = try await cap.shell.run("diff -u x y")
        #expect(status == .success)
        #expect(cap.stdout == "")
    }

    @Test func diffSimpleChangeShowsHunk() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        write("a\nb\nc\n", to: "x", in: dir)
        write("a\nB\nc\n", to: "y", in: dir)
        let status = try await cap.shell.run("diff -u x y")
        #expect(status == .failure)
        #expect(cap.stdout == """
            --- x
            +++ y
            @@ -1,3 +1,3 @@
             a
            -b
            +B
             c

            """)
    }

    @Test func diffPureAdditionAtEnd() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        write("a\nb\n", to: "x", in: dir)
        write("a\nb\nc\n", to: "y", in: dir)
        try await cap.shell.run("diff -u x y")
        #expect(cap.stdout == """
            --- x
            +++ y
            @@ -1,2 +1,3 @@
             a
             b
            +c

            """)
    }

    @Test func diffPureDeletion() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        write("a\nb\nc\n", to: "x", in: dir)
        write("a\nc\n", to: "y", in: dir)
        try await cap.shell.run("diff -u x y")
        #expect(cap.stdout == """
            --- x
            +++ y
            @@ -1,3 +1,2 @@
             a
            -b
             c

            """)
    }

    @Test func diffSeparateChangesProduceTwoHunks() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        // Each "X" line changes; the runs are far enough apart that
        // their context windows don't merge (gap > 2 * context).
        let textA = (1...20).map { "line\($0)" }.joined(separator: "\n") + "\n"
        var bArr = (1...20).map { "line\($0)" }
        bArr[1] = "LINE2"   // change at line 2
        bArr[18] = "LINE19" // change at line 19
        let textB = bArr.joined(separator: "\n") + "\n"
        write(textA, to: "x", in: dir)
        write(textB, to: "y", in: dir)
        try await cap.shell.run("diff -u x y")
        // Expect two `@@ ... @@` headers.
        let hunkCount = cap.stdout.components(separatedBy: "@@ -")
            .count - 1
        #expect(hunkCount == 2)
        #expect(cap.stdout.contains("-line2"))
        #expect(cap.stdout.contains("+LINE2"))
        #expect(cap.stdout.contains("-line19"))
        #expect(cap.stdout.contains("+LINE19"))
    }

    @Test func diffCustomContextSize() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        write("a\nb\nc\nd\ne\nf\n", to: "x", in: dir)
        write("a\nb\nc\nD\ne\nf\n", to: "y", in: dir)
        try await cap.shell.run("diff -u 1 x y")
        #expect(cap.stdout == """
            --- x
            +++ y
            @@ -3,3 +3,3 @@
             c
            -d
            +D
             e

            """)
    }

    @Test func diffStdinViaDash() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        write("hello\nworld\n", to: "fixed", in: dir)
        try await cap.shell.run(
            "printf 'hello\\nWORLD\\n' | diff -u - fixed")
        #expect(cap.stdout.contains("-WORLD"))
        #expect(cap.stdout.contains("+world"))
    }

    @Test func diffMissingFileFails() async throws {
        let (cap, dir) = try makeShell(); defer { cleanup(dir) }
        let status = try await cap.shell.run("diff nope nope2")
        #expect(status == ExitStatus(2))
        #expect(cap.stderr.contains("diff:"))
    }
}
