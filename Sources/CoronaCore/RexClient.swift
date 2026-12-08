import Foundation

public struct RexSessionSummary: Codable, Sendable, Equatable {
    public let sessionId: String
    public let label: String

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case label
    }
}

public struct RexBlockSummary: Codable, Sendable, Equatable {
    public let blockId: String
    public let label: String?
    public let windowId: String?

    enum CodingKeys: String, CodingKey {
        case blockId = "block_id"
        case label
        case windowId = "window_id"
    }
}

public struct RexProcessInfo: Codable, Sendable, Equatable {
    public struct Proc: Codable, Sendable, Equatable {
        public let pid: Int?
        public let name: String?
        public let path: String?
        public let invokedPath: String?
        public let argv0: String?
        public let cwd: String?

        public init(
            pid: Int? = nil,
            name: String? = nil,
            path: String? = nil,
            invokedPath: String? = nil,
            argv0: String? = nil,
            cwd: String? = nil
        ) {
            self.pid = pid
            self.name = name
            self.path = path
            self.invokedPath = invokedPath
            self.argv0 = argv0
            self.cwd = cwd
        }

        enum CodingKeys: String, CodingKey {
            case pid, name, path, argv0, cwd
            case invokedPath = "invoked_path"
        }
    }

    public let foreground: Proc?
    public let child: Proc?
    public let ancestors: [Proc]?
    public let home: String?

    public init(
        foreground: Proc? = nil,
        child: Proc? = nil,
        ancestors: [Proc]? = nil,
        home: String? = nil
    ) {
        self.foreground = foreground
        self.child = child
        self.ancestors = ancestors
        self.home = home
    }
}

public struct RexHostEntry: Codable, Sendable, Equatable {
    public struct HostDetail: Codable, Sendable, Equatable {
        public let id: String
        public let label: String
        public let endpoints: [String]
    }
    public let host: HostDetail
}

public struct DiscoveredAgentPane: Sendable, Equatable {
    public let agent: AgentKind
    public let sessionId: String
    public let sessionLabel: String
    public let blockId: String
    public let pid: Int?
    public let cwd: String
    public let agentSessionId: String?
    public let transcriptPath: String?
    public let isMidTurn: Bool

    public init(
        agent: AgentKind,
        sessionId: String,
        sessionLabel: String,
        blockId: String,
        pid: Int?,
        cwd: String,
        agentSessionId: String?,
        transcriptPath: String?,
        isMidTurn: Bool
    ) {
        self.agent = agent
        self.sessionId = sessionId
        self.sessionLabel = sessionLabel
        self.blockId = blockId
        self.pid = pid
        self.cwd = cwd
        self.agentSessionId = agentSessionId
        self.transcriptPath = transcriptPath
        self.isMidTurn = isMidTurn
    }
}

public struct RexClient: Sendable {
    public let binary: String
    public let host: String?
    public let runner: any ProcessRunning

    public init(binary: String, host: String? = nil, runner: any ProcessRunning = SystemProcessRunner()) {
        self.binary = binary
        self.host = host
        self.runner = runner
    }

    public func forHost(_ hostLabel: String) -> RexClient {
        RexClient(binary: binary, host: hostLabel, runner: runner)
    }

    private func prefixArgs(_ args: [String]) -> [String] {
        if let host, !host.isEmpty {
            return ["-S", host] + args
        }
        return args
    }

    public func listSessions() async throws -> [RexSessionSummary] {
        struct Wrapper: Codable { let sessions: [RexSessionSummary] }
        let out = try await runner.runChecked(binary, arguments: prefixArgs(["ls", "--json"]), timeoutSeconds: 15)
        return try JSONDecoder().decode(Wrapper.self, from: Data(out.utf8)).sessions
    }

    public func listBlocks(sessionId: String) async throws -> [RexBlockSummary] {
        struct Wrapper: Codable { let blocks: [RexBlockSummary] }
        let out = try await runner.runChecked(
            binary,
            arguments: prefixArgs(["block", "ls", "-s", sessionId, "--json"]),
            timeoutSeconds: 15
        )
        return try JSONDecoder().decode(Wrapper.self, from: Data(out.utf8)).blocks
    }

    public func inspectProcess(sessionId: String, blockId: String) async throws -> RexProcessInfo {
        let out = try await runner.runChecked(
            binary,
            arguments: prefixArgs(["block", "call", "-s", sessionId, "-b", blockId, "process"]),
            timeoutSeconds: 10
        )
        return try JSONDecoder().decode(RexProcessInfo.self, from: Data(out.utf8))
    }

    public func capture(sessionId: String, blockId: String, trim: Bool = true) async throws -> String {
        var args = ["capture", "-s", sessionId, "-b", blockId]
        if trim { args.append("--trim") }
        return try await runner.runChecked(binary, arguments: prefixArgs(args), timeoutSeconds: 10)
    }

    public func sendKey(sessionId: String, blockId: String, key: String) async throws {
        _ = try await runner.runChecked(
            binary,
            arguments: prefixArgs(["send-key", "-s", sessionId, "-b", blockId, key]),
            timeoutSeconds: 10
        )
    }

    public func sendText(sessionId: String, blockId: String, text: String, submit: Bool = true) async throws {
        var args = ["send"]
        if submit { args.append("--submit") }
        args += ["-s", sessionId, "-b", blockId, text]
        _ = try await runner.runChecked(binary, arguments: prefixArgs(args), timeoutSeconds: 10)
    }

    public func createSession(label: String, cwd: String) async throws -> (sessionId: String, blockId: String?) {
        struct Window: Codable {
            let blockIds: [String]?
            enum CodingKeys: String, CodingKey { case blockIds = "block_ids" }
        }
        struct Resp: Codable {
            let sessionId: String
            let initialWindows: [Window]?
            enum CodingKeys: String, CodingKey {
                case sessionId = "session_id"
                case initialWindows = "initial_windows"
            }
        }
        let out = try await runner.runChecked(
            binary,
            arguments: prefixArgs(["new", label, "-c", cwd, "--json"]),
            timeoutSeconds: 20
        )
        let resp = try JSONDecoder().decode(Resp.self, from: Data(out.utf8))
        return (resp.sessionId, resp.initialWindows?.first?.blockIds?.first)
    }

    public func runInSession(
        sessionId: String,
        cwd: String,
        label: String,
        command: [String]
    ) async throws -> String {
        struct Resp: Codable {
            let blockIds: [String]
            enum CodingKeys: String, CodingKey { case blockIds = "block_ids" }
        }
        let args = ["run", "-s", sessionId, "-c", cwd, "--label", label, "--json", "--"] + command
        let out = try await runner.runChecked(binary, arguments: prefixArgs(args), timeoutSeconds: 20)
        let resp = try JSONDecoder().decode(Resp.self, from: Data(out.utf8))
        return resp.blockIds.first ?? ""
    }

    public func killSession(_ sessionId: String) async throws {
        _ = try await runner.runChecked(binary, arguments: prefixArgs(["kill", sessionId]), timeoutSeconds: 15)
    }

    public func listHosts() async throws -> [RexHostEntry] {
        struct Resp: Codable { let hosts: [RexHostEntry] }
        let out = try await runner.runChecked(binary, arguments: ["hosts", "--json"], timeoutSeconds: 10)
        return try JSONDecoder().decode(Resp.self, from: Data(out.utf8)).hosts
    }

    public func addHost(label: String, endpoint: String) async throws {
        _ = try await runner.runChecked(binary, arguments: ["hosts", "add", label, endpoint], timeoutSeconds: 15)
    }

    /// Identifies whether a Rex foreground/ancestor process is a supported AI coding agent.
    public static func detectAgent(from proc: RexProcessInfo) -> AgentKind? {
        let candidates = [
            proc.foreground?.name,
            proc.foreground?.path,
            proc.foreground?.invokedPath,
            proc.foreground?.argv0,
        ].compactMap { $0?.lowercased() }

        for text in candidates {
            if text == "agy" || text.hasSuffix("/agy") || text.contains("antigravity") {
                return .agy
            }
            if text == "claude" || text.hasSuffix("/claude") || text.contains("claude-code") {
                return .claude
            }
            if text == "codex" || text.hasSuffix("/codex") {
                return .codex
            }
            if text == "gemini" || text.hasSuffix("/gemini") {
                return .gemini
            }
            if text == "opencode" || text.hasSuffix("/opencode") {
                return .opencode
            }
            if text == "pi" || text.hasSuffix("/pi") {
                return .pi
            }
            if text == "copilot" || text.hasSuffix("/copilot") {
                return .copilot
            }
            if text == "crush" || text.hasSuffix("/crush") {
                return .crush
            }
        }
        return nil
    }

    /// Encodes a local directory path the way Claude Code names `~/.claude/projects/<encoded>`.
    public static func claudeEncodedProjectDir(for cwd: String) -> String {
        let normalized = cwd.hasSuffix("/") && cwd.count > 1 ? String(cwd.dropLast()) : cwd
        return normalized.map { ch -> Character in
            (ch == "/" || ch == "_" || ch == ".") ? "-" : ch
        }.reduce("") { $0 + String($1) }
    }

    /// Heuristic: detects whether a terminal capture looks mid-turn (spinner/thinking/working).
    public static func looksMidTurn(_ captureText: String) -> Bool {
        let tail = captureText.split(separator: "\n").suffix(12).joined(separator: "\n")
        let markers = [
            "esc to interrupt",
            "Thinking",
            "Working",
            "Running…",
            "✻",
            "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏",
        ]
        return markers.contains { tail.localizedCaseInsensitiveContains($0) }
    }

    /// Resolves the most likely active session UUID + transcript file for Claude Code, Codex, or Antigravity CLI.
    public func resolveTranscript(agent: AgentKind, cwd: String, pid: Int?) async -> (sessionId: String?, path: String?) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        // First try lsof on the exact PID for an open transcript/conversation DB.
        if let pid,
           let lsof = try? await runner.run("lsof", arguments: ["-Fn", "-p", String(pid)], timeoutSeconds: 4),
           lsof.succeeded
        {
            for line in lsof.stdout.split(separator: "\n") where line.hasPrefix("n") {
                let path = String(line.dropFirst())
                if path.hasSuffix(".jsonl"),
                   path.contains("/.claude/projects/") || path.contains("/.codex/sessions/")
                {
                    let id = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                    return (id, path)
                }
                if agent == .agy,
                   path.contains("/.gemini/antigravity-cli/conversations/"),
                   path.hasSuffix(".db") || path.hasSuffix(".db-wal")
                {
                    let basePath = path.hasSuffix(".db-wal") ? String(path.dropLast(4)) : path
                    let id = URL(fileURLWithPath: basePath).deletingPathExtension().lastPathComponent
                    return (id, basePath)
                }
            }
        }

        // Fallback for Claude Code: newest .jsonl under ~/.claude/projects/<encoded-cwd>/
        if agent == .claude {
            let encoded = Self.claudeEncodedProjectDir(for: cwd)
            let dir = "\(home)/.claude/projects/\(encoded)"
            if let newest = Self.newestFile(in: dir, withExtension: "jsonl") {
                let id = URL(fileURLWithPath: newest).deletingPathExtension().lastPathComponent
                return (id, newest)
            }
        }

        // Fallback for Codex: newest .jsonl under ~/.codex/sessions/
        if agent == .codex {
            let dir = "\(home)/.codex/sessions"
            if let newest = Self.newestFile(in: dir, withExtension: "jsonl", recursive: true) {
                let id = URL(fileURLWithPath: newest).deletingPathExtension().lastPathComponent
                return (id, newest)
            }
        }

        return (nil, nil)
    }

    private static func newestFile(in directory: String, withExtension ext: String, recursive: Bool = false) -> String? {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: directory)
        guard fm.fileExists(atPath: directory) else { return nil }

        var bestPath: String?
        var bestDate = Date.distantPast

        if recursive {
            guard let enumerator = fm.enumerator(
                at: url,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]
            ) else { return nil }
            for case let fileURL as URL in enumerator where fileURL.pathExtension == ext {
                let vals = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
                let mtime = vals?.contentModificationDate ?? .distantPast
                if mtime > bestDate {
                    bestDate = mtime
                    bestPath = fileURL.path
                }
            }
        } else {
            guard let items = try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.contentModificationDateKey]
            ) else { return nil }
            for fileURL in items where fileURL.pathExtension == ext {
                let vals = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
                let mtime = vals?.contentModificationDate ?? .distantPast
                if mtime > bestDate {
                    bestDate = mtime
                    bestPath = fileURL.path
                }
            }
        }

        return bestPath
    }

    /// Scans all local Rex sessions and returns every pane actively running a supported AI agent.
    public func discoverActiveAgents() async throws -> [DiscoveredAgentPane] {
        let sessions = try await listSessions()
        var found: [DiscoveredAgentPane] = []

        for session in sessions {
            guard let blocks = try? await listBlocks(sessionId: session.sessionId) else { continue }
            for block in blocks {
                guard let proc = try? await inspectProcess(sessionId: session.sessionId, blockId: block.blockId) else {
                    continue
                }
                guard let agent = Self.detectAgent(from: proc) else { continue }
                let cwd = proc.foreground?.cwd ?? FileManager.default.homeDirectoryForCurrentUser.path
                let pid = proc.foreground?.pid
                let screen = (try? await capture(sessionId: session.sessionId, blockId: block.blockId)) ?? ""
                let transcript = await resolveTranscript(agent: agent, cwd: cwd, pid: pid)

                found.append(DiscoveredAgentPane(
                    agent: agent,
                    sessionId: session.sessionId,
                    sessionLabel: session.label,
                    blockId: block.blockId,
                    pid: pid,
                    cwd: cwd,
                    agentSessionId: transcript.sessionId,
                    transcriptPath: transcript.path,
                    isMidTurn: Self.looksMidTurn(screen)
                ))
            }
        }
        return found
    }
}
