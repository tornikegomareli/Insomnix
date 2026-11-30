import Foundation

/// Counts the agent processes that run on this Mac. The load is the CPU use of
/// those processes and of everything they started, such as builds and tests.
nonisolated enum Roster {
    nonisolated struct Sample: Sendable {
        /// One count per agent, in the order of `AgentID`.
        var counts = [0, 0, 0, 0, 0]
        var load = 0.0
    }

    @concurrent
    static func sample() async -> Sample {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,ppid=,pcpu=,args="]
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return Sample() }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()

        struct Entry {
            let parent: Int32
            let cpu: Double
            let agent: Int?
        }
        var entries: [Int32: Entry] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            // `ps` prints the decimal mark of the user's locale.
            guard fields.count >= 4, let pid = Int32(fields[0]), let parent = Int32(fields[1]),
                  let cpu = Double(fields[2].replacingOccurrences(of: ",", with: ".")) else { continue }
            var name = fields[3].split(separator: "/").last.map(String.init) ?? ""
            // A command line tool that runs on node shows its script as the first argument.
            if ["node", "bun", "deno"].contains(name), fields.count > 4,
               let script = fields[4].split(separator: " ").first?.split(separator: "/").last {
                name = script.replacingOccurrences(of: ".js", with: "")
            }
            let agent: Int?
            switch name {
            case "claude": agent = 0
            case "codex": agent = 1
            case "pi": agent = 2
            case "cursor-agent": agent = 3
            case "Cursor" where fields[3].hasSuffix("/Contents/MacOS/Cursor"): agent = 3
            case "grok", "grok-cli": agent = 4
            default: agent = nil
            }
            entries[pid] = Entry(parent: parent, cpu: cpu, agent: agent)
        }

        var sample = Sample()
        for entry in entries.values {
            if let agent = entry.agent { sample.counts[agent] += 1 }
            // A process counts toward the load if it is an agent or has one as an ancestor.
            var ancestor: Entry? = entry
            for _ in 0..<32 {
                guard let current = ancestor else { break }
                if current.agent != nil {
                    sample.load += entry.cpu
                    break
                }
                ancestor = entries[current.parent]
            }
        }
        return sample
    }
}
