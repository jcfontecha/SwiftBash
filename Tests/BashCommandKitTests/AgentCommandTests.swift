import Foundation
import Testing
@testable import BashInterpreter
@testable import BashCommandKit

/// Commands coding agents write, and what macOS's own bash and tools print
/// for each. The mix follows about 150,000 shell calls agents made.
@Suite(.timeLimit(.minutes(1))) struct AgentCommandTests {

    private static let files = [
        "main.vml": #"""
            <Output profile="vertical-1080p30" background="#000000" />
            <Asset id="queue" file="./media/queue.mov" />
            <Asset id="oven" file="./media/oven.mov" />
            <Sequence id="main">
              <Storyline>
                <Clip ref="queue" range="2.1s..4.4s" audio="off" />
                <Clip ref="oven" range="11.6s..13s" gain="-4dB" />
                <Clip ref="oven" range="19s..22.5s" />
              </Storyline>
            </Sequence>

            """#,
        "words.json": #"""
            [{"w":"they","t":0.1},{"w":"open","t":0.4},{"w":"at","t":0.7},{"w":"six","t":1.2}]

            """#,
        "components/title.tsx": #"""
            import { interpolate, useCurrentFrame } from "remotion";
            export default function Title({ text }: { text: string }) {
              const frame = useCurrentFrame();
              const y = interpolate(frame, [0, 12], [40, 0]);
              return <h1 style={{ transform: `translateY(${y}px)` }}>{text}</h1>;
            }

            """#,
        "components/card.tsx": #"""
            import { spring } from "remotion";
            export const Card = () => null;

            """#,
        "log.txt": #"""
            info start
            error: a
            info x
            error: b
            error: a

            """#,
        "nums.txt": #"""
            10
            9
            2
            33
            1

            """#,
        "csv.txt": #"""
            a,1,x y
            b,2,z
            c,3,

            """#,
        "empty.txt": #"""

            """#,
        "nonl.txt": #"""
            one
            two
            """#
    ]

    static let commands: [(script: String, output: String)] = [
        (#"grep -oE 'range="[^"]+"' main.vml"#, #"""
            range="2.1s..4.4s"
            range="11.6s..13s"
            range="19s..22.5s"

            """#),
        (#"grep -on 'ref="[a-z]*"' main.vml"#, #"""
            6:ref="queue"
            7:ref="oven"
            8:ref="oven"

            """#),
        (#"grep -c '' main.vml"#, #"""
            10

            """#),
        (#"grep -c '' empty.txt nonl.txt"#, #"""
            empty.txt:0
            nonl.txt:2

            """#),
        (#"grep -nA1 'Storyline' main.vml"#, #"""
            5:  <Storyline>
            6-    <Clip ref="queue" range="2.1s..4.4s" audio="off" />
            --
            9:  </Storyline>
            10-</Sequence>

            """#),
        (#"grep -2 'queue.mov' main.vml"#, #"""
            <Output profile="vertical-1080p30" background="#000000" />
            <Asset id="queue" file="./media/queue.mov" />
            <Asset id="oven" file="./media/oven.mov" />
            <Sequence id="main">

            """#),
        (#"grep -rhoE '\b[a-z]+\(' components | sort | uniq -c | sort -rn | awk '{print $1, $2}'"#, #"""
            1 interpolate(

            """#),
        (#"grep '^error' log.txt | sort | uniq -c | sort -rn | awk '{print $1, $3}'"#, #"""
            2 a
            1 b

            """#),
        (#"grep 'error\|start' log.txt"#, #"""
            info start
            error: a
            error: b
            error: a

            """#),
        (#"grep -F '[0, 12]' components/title.tsx"#, #"""
              const y = interpolate(frame, [0, 12], [40, 0]);

            """#),
        (#"grep '\[0, 12\]' components/title.tsx"#, #"""
              const y = interpolate(frame, [0, 12], [40, 0]);

            """#),
        (#"grep '[[:digit:]]\{2\}' nums.txt"#, #"""
            10
            33

            """#),
        (#"grep -E '[^[:space:]]+\.mov' -o main.vml"#, #"""
            file="./media/queue.mov
            file="./media/oven.mov

            """#),
        (#"grep -e start -e ': b' log.txt"#, #"""
            info start
            error: b

            """#),
        (#"grep -m1 error log.txt"#, #"""
            error: a

            """#),
        (#"grep -L error log.txt main.vml"#, #"""
            main.vml

            """#),
        (#"grep -w 'x' log.txt"#, #"""
            info x

            """#),
        (#"grep -x 'info x' log.txt"#, #"""
            info x

            """#),
        (#"grep -n 'style={{' components/title.tsx"#, #"""
            5:  return <h1 style={{ transform: `translateY(${y}px)` }}>{text}</h1>;

            """#),
        (#"grep error nofile.txt 2>/dev/null; echo "rc $?""#, #"""
            rc 2

            """#),
        (#"sed -i.bak 's/19s/18s/' main.vml; diff main.vml.bak main.vml; ls"#, #"""
            8c8
            <     <Clip ref="oven" range="19s..22.5s" />
            ---
            >     <Clip ref="oven" range="18s..22.5s" />
            components
            csv.txt
            empty.txt
            log.txt
            main.vml
            main.vml.bak
            nonl.txt
            nums.txt
            words.json

            """#),
        (#"sed -i '' 's/off/on/' main.vml && grep -c 'audio="on"' main.vml"#, #"""
            1

            """#),
        (#"sed -i '' -e 's/queue/line/g' -e '1d' main.vml && head -2 main.vml"#, #"""
            <Asset id="line" file="./media/line.mov" />
            <Asset id="oven" file="./media/oven.mov" />

            """#),
        (#"sed 's/[^[]*\[//' words.json"#, #"""
            {"w":"they","t":0.1},{"w":"open","t":0.4},{"w":"at","t":0.7},{"w":"six","t":1.2}]

            """#),
        (#"awk -F, '{print $2}' csv.txt | paste -sd, -"#, #"""
            1,2,3

            """#),
        (#"paste -sd' ' - < nums.txt"#, #"""
            10 9 2 33 1

            """#),
        (#"paste -d: nums.txt log.txt"#, #"""
            10:info start
            9:error: a
            2:info x
            33:error: b
            1:error: a

            """#),
        (#"sort log.txt | uniq -d"#, #"""
            error: a

            """#),
        (#"sort log.txt | uniq -u"#, #"""
            error: b
            info start
            info x

            """#),
        (#"ls *.txt"#, #"""
            csv.txt
            empty.txt
            log.txt
            nonl.txt
            nums.txt

            """#),
        (#"ls -d */"#, #"""
            components/

            """#),
        (#"ls main.vml components"#, #"""
            main.vml

            components:
            card.tsx
            title.tsx

            """#),
        (#"cat nope 2>/dev/null | head -1; echo "${PIPESTATUS[0]}""#, #"""
            1

            """#),
        (#"false | true; echo "${PIPESTATUS[@]}""#, #"""
            1 0

            """#),
        (#"[[ "a1" =~ ^a([0-9])$ ]] && echo "${BASH_REMATCH[1]}""#, #"""
            1

            """#),
        (#"[[ "clip.mov" =~ \.(mov|mp4)$ ]] && echo "${BASH_REMATCH[0]} ${BASH_REMATCH[1]}""#, #"""
            .mov mov

            """#),
        (#"re='^([a-z]+): (.)'; [[ "error: b" =~ $re ]] && echo "${BASH_REMATCH[2]}""#, #"""
            b

            """#),
        (#"[[ "a.b" =~ "a.b" ]] && echo literal; [[ "axb" =~ "a.b" ]] || echo no"#, #"""
            literal
            no

            """#),
        (#"diff <(sort nums.txt) <(sort -n nums.txt)"#, #"""
            2d1
            < 10
            4d2
            < 33
            5a4,5
            > 10
            > 33

            """#),
        (#"column -t -s, csv.txt | awk '{print $1,$2}'"#, #"""
            a 1
            b 2
            c 3

            """#),
        (#"for t in 0.5 1 1.5; do echo "at $t"; done | while read -r _ t; do echo "{\"file\":\"$t.jpg\"}" | jq -r .file; done | paste -sd' ' -"#, #"""
            0.5.jpg 1.jpg 1.5.jpg

            """#)
    ]

    @Test(arguments: commands.indices)
    func printsWhatBashPrints(_ index: Int) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("agent-commands-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, text) in Self.files {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let cap = CapturingShell()
        cap.shell.registerStandardCommands()
        cap.shell.environment.workingDirectory = root.path
        let (script, output) = Self.commands[index]
        try await cap.shell.run(script)
        #expect(cap.stdout == output, "\(script)\n\(cap.stderr)")
    }
}
