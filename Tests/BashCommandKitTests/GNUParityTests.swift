import Testing
import Foundation
@testable import BashInterpreter
@testable import BashCommandKit

/// File and scripting commands with the output GNU bash 5.2 and
/// coreutils 9 give for them. Each script runs in a folder of its own
/// holding the files below, with stderr sent to stdout.
@Suite(.timeLimit(.minutes(1))) struct GNUParityTests {

    static let files = [
        "a.txt": "one\ntwo\nthree\n",
        "b.txt": "x  one 1\nx two 2\nx two 2\nabc\n",
        "c.csv": "a,3,q\nb,10,w\n",
        "gaps.txt": "p1\nb\n\n\np2\nc\n",
        "dir/one.txt": "in dir one\n",
        "other/keep.txt": "keep\n",
        "script.sh": "#!/bin/bash\necho script $1 $#\n"
    ]

    static let cases: [(script: String, output: String)] = [
        // Redirections with a descriptor after a compound command.
        (#"(ls nope) 2>/dev/null || echo failed"#, "failed\n"),
        (#"{ ls nope; echo in; } 2>/dev/null"#, "in\n"),
        (#"for f in nope a.txt; do cat $f; done 2>/dev/null | head -1"#, "one\n"),
        (#"if true; then false; fi 2>/dev/null; echo $?"#, "1\n"),
        (#"(false) 2>/dev/null; echo $?"#, "1\n"),
        (#"f() { echo out; ls nope; } 2>/dev/null; f"#, "out\n"),
        // cp
        ("cp a.txt b.txt; cat b.txt", "one\ntwo\nthree\n"),
        ("cp -f a.txt b.txt && cp -p a.txt b.txt && cp -n c.csv b.txt; head -1 b.txt", "one\n"),
        ("cp dir x; echo $?", "cp: -r not specified; omitting directory 'dir'\n1\n"),
        ("cp -a dir copy; ls copy", "one.txt\n"),
        ("cp -r dir other; ls other/dir", "one.txt\n"),
        ("cp -R dir/. other/; ls other", "keep.txt\none.txt\n"),
        ("cp -t other a.txt c.csv; ls other", "a.txt\nc.csv\nkeep.txt\n"),
        ("cp -v a.txt dir", "'a.txt' -> 'dir/a.txt'\n"),
        ("cp a.txt a.txt; echo $?", "cp: 'a.txt' and 'a.txt' are the same file\n1\n"),
        ("cp -r dir dir/in", "cp: cannot copy a directory, 'dir', into itself, 'dir/in'\n"),
        ("cp nope b.txt; echo $?", "cp: cannot stat 'nope': No such file or directory\n1\n"),
        // mv
        ("mv a.txt b.txt; cat b.txt; ls a.txt", "one\ntwo\nthree\nls: a.txt: No such file or directory\n"),
        ("mv -f a.txt b.txt; mv -n c.csv b.txt; ls c.csv; head -1 b.txt", "c.csv\none\n"),
        ("mv -v a.txt dir", "renamed 'a.txt' -> 'dir/a.txt'\n"),
        ("mv nope x; echo $?", "mv: cannot stat 'nope': No such file or directory\n1\n"),
        ("mkdir other/dir; touch other/dir/x; mv dir other; ls dir",
         "mv: cannot move 'dir' to 'other/dir': Directory not empty\none.txt\n"),
        ("sed 's/one/1/' a.txt > t && mv t a.txt; head -1 a.txt; ls", """
            1
            a.txt
            b.txt
            c.csv
            dir
            gaps.txt
            other
            script.sh\n
            """),
        // rm, mkdir, rmdir, du
        ("rm nope; echo $?", "rm: cannot remove 'nope': No such file or directory\n1\n"),
        ("rm dir; echo $?", "rm: cannot remove 'dir': Is a directory\n1\n"),
        ("mkdir e; rm e; rm -d e; rm -v a.txt", "rm: cannot remove 'e': Is a directory\nremoved 'a.txt'\n"),
        ("mkdir dir; mkdir -v new", "mkdir: cannot create directory 'dir': File exists\nmkdir: created directory 'new'\n"),
        ("rmdir dir", "rmdir: failed to remove 'dir': Directory not empty\n"),
        ("du -b a.txt", "14\ta.txt\n"),
        // wc and uniq columns
        ("wc -l < a.txt", "3\n"),
        ("wc a.txt", " 3  3 14 a.txt\n"),
        ("wc -l a.txt b.txt", " 3 a.txt\n 4 b.txt\n 7 total\n"),
        ("cat a.txt | wc", "      3       3      14\n"),
        ("uniq -c b.txt | head -1", "      1 x  one 1\n"),
        // sed
        (#"sed '1i\first' a.txt | head -2"#, "first\none\n"),
        (#"sed 's/.*/\U&/' a.txt"#, "ONE\nTWO\nTHREE\n"),
        (#"echo 'one TWO' | sed -E 's/(\w+) (\w+)/\u\1-\L\2\E-X/'"#, "One-two-X\n"),
        (#"sed -z 's/\n/,/g' a.txt"#, "one,two,three,"),
        // awk
        ("awk -F, -v OFS=';' '{$1=$1; print}' c.csv", "a;3;q\nb;10;w\n"),
        (#"awk '{print > "part_" NR ".txt"}' a.txt; ls part_*"#, "part_1.txt\npart_2.txt\npart_3.txt\n"),
        (#"awk 'BEGIN{RS=""}{print NR": "$1}' gaps.txt"#, "1: p1\n2: p2\n"),
        (#"echo a:b:c | awk 'BEGIN{RS=":"}{printf "%s.", $1}'"#, "a.b.c."),
        (#"awk '{n=split($0,p,""); print n, p[1]}' a.txt"#, "3 o\n3 t\n5 t\n"),
        // Others
        ("diff -q a.txt b.txt; echo $?", "Files a.txt and b.txt differ\n1\n"),
        ("seq 0 0.5 1; seq 0 0.1 0.3 | tail -1; seq -f '%03g' 2", "0.0\n0.5\n1.0\n0.3\n001\n002\n"),
        ("seq 3 | paste -sd+", "1+2+3\n"),
        ("date -u -d @0 +%F", "1970-01-01\n"),
        ("env FOO=1 bash -c 'echo $FOO'; echo [$FOO]", "1\n[]\n"),
        ("FOO=1; env -u FOO bash -c 'echo [$FOO]'", "[]\n"),
        // Shell
        (#"IFS=, read -ra p <<< "x,y,z"; echo "${p[1]} ${#p[@]}""#, "y 3\n"),
        (#"read -rp "" q <<< v; echo $q"#, "v\n"),
        ("read -r -d '' t <<'X'\n1\n2\nX\necho \"$? $t\"", "1 1\n2\n"),
        (#"echo "$(<a.txt)"; x=$(<nope); echo "$?""#, "one\ntwo\nthree\nnope: No such file or directory\n1\n"),
        ("readonly R=1; (R=2; echo no); echo $R", "R: readonly variable\n1\n"),
        ("declare -gr R=1; (R=2; echo no); echo $R", "R: readonly variable\n1\n"),
        ("pushd dir >/dev/null; ls; popd >/dev/null; ls | head -1; popd",
         "one.txt\na.txt\npopd: directory stack empty\n"),
        ("chmod +x script.sh && ./script.sh arg", "script arg 1\n"),
        ("./script.sh; echo $?", "./script.sh: Permission denied\n126\n"),
        ("dir/nope; echo $?", "dir/nope: No such file or directory\n127\n"),
        ("cd nope; echo $?", "cd: nope: No such file or directory\n1\n")
    ]

    @Test(arguments: cases.indices) func matches(index: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("parity-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        for (path, text) in Self.files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        let cap = CapturingShell()
        cap.shell.registerStandardCommands()
        cap.shell.environment.workingDirectory = folder.path
        try await cap.shell.run("exec_all() {\n\(Self.cases[index].script)\n}\nexec_all 2>&1")
        // Where bash says `bash: line N:`, this shell names its script.
        let output = cap.stdout.replacing(#/(?m)^swift-bash: (line \d+: )?/#, with: "")
        #expect(output == Self.cases[index].output, "\(Self.cases[index].script)\n\(output)")
    }

    /// The path a command was given is all it may print: the resolved
    /// one is the host's.
    @Test(arguments: [
        "cp nope x", "mv nope x", "rm nope", "mkdir dir/a/b", "rmdir nope", "cat nope", "head nope", "tail nope",
        "wc nope", "sort nope", "grep x nope", "sed p nope", "sed -i p nope", "awk 1 nope", "cut -c1 nope", "ln -s a a",
        "touch no/file", "chmod 600 nope", "stat nope", "du nope", "ls nope", "find nope", "diff nope a", "cmp nope a",
        "tee no/file < /dev/null", "echo > no/file", "cat < nope", "truncate -s 0 no/file", "split nope", "od nope"
    ]) func namesNoHostPath(script: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("parity-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "a\n".write(to: folder.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        let cap = CapturingShell()
        cap.shell.registerStandardCommands()
        cap.shell.environment.workingDirectory = folder.path
        _ = try await cap.shell.run(script)
        #expect(!cap.stderr.isEmpty)
        #expect(!cap.stderr.contains(folder.path), "\(cap.stderr)")
    }
}
