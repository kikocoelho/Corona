import Foundation

public enum AgentKind: String, Codable, Sendable, Equatable {
    case agy
    case claude
    case codex
    case gemini
    case opencode
    case pi
    case copilot
    case crush

    public var displayName: String {
        switch self {
        case .agy: return "Antigravity CLI"
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        case .opencode: return "OpenCode"
        case .pi: return "Pi"
        case .copilot: return "Copilot CLI"
        case .crush: return "Crush"
        }
    }

    public func resumeCommand(sessionId: String?, extraFlags: [String] = []) -> [String] {
        switch self {
        case .agy:
            if let id = sessionId, !id.isEmpty {
                return ["agy", "--resume", id] + extraFlags
            }
            return ["agy", "--continue"] + extraFlags
        case .claude:
            if let id = sessionId, !id.isEmpty {
                return ["claude", "--resume", id] + extraFlags
            }
            return ["claude", "--continue"] + extraFlags
        case .codex:
            if let id = sessionId, !id.isEmpty {
                return ["codex", "resume", id] + extraFlags
            }
            return ["codex"] + extraFlags
        case .gemini:
            if let id = sessionId, !id.isEmpty {
                return ["gemini", "--resume", id] + extraFlags
            }
            return ["gemini"] + extraFlags
        case .opencode:
            if let id = sessionId, !id.isEmpty {
                return ["opencode", "--session", id] + extraFlags
            }
            return ["opencode"] + extraFlags
        case .pi:
            if let id = sessionId, !id.isEmpty {
                return ["pi", "--session", id] + extraFlags
            }
            return ["pi"] + extraFlags
        case .copilot:
            if let id = sessionId, !id.isEmpty {
                return ["copilot", "--resume", id] + extraFlags
            }
            return ["copilot"] + extraFlags
        case .crush:
            if let id = sessionId, !id.isEmpty {
                return ["crush", "--session", id] + extraFlags
            }
            return ["crush"] + extraFlags
        }
    }
}

public struct GitAnchor: Codable, Sendable, Equatable {
    public var repoRoot: String
    public var branch: String
    public var headCommit: String
    /// SHA-256 fingerprint of `git status --porcelain` + `git diff` at lid-close time.
    public var workingTreeHash: String
    public var hadDirtyFiles: Bool

    public init(
        repoRoot: String,
        branch: String,
        headCommit: String,
        workingTreeHash: String,
        hadDirtyFiles: Bool
    ) {
        self.repoRoot = repoRoot
        self.branch = branch
        self.headCommit = headCommit
        self.workingTreeHash = workingTreeHash
        self.hadDirtyFiles = hadDirtyFiles
    }
}

public struct HandedOffSession: Codable, Sendable, Equatable, Identifiable {
    public var id: String { localBlockId }
    public var agent: AgentKind
    public var localSessionId: String
    public var localBlockId: String
    public var remoteSessionId: String
    public var remoteBlockId: String
    public var cwd: String
    public var repoRoot: String?
    public var gitAnchor: GitAnchor?
    public var agentSessionId: String?
    public var transcriptPath: String?
    public var wasMidTurn: Bool
    public var handedOffAt: Date

    public init(
        agent: AgentKind,
        localSessionId: String,
        localBlockId: String,
        remoteSessionId: String,
        remoteBlockId: String,
        cwd: String,
        repoRoot: String?,
        gitAnchor: GitAnchor?,
        agentSessionId: String?,
        transcriptPath: String?,
        wasMidTurn: Bool,
        handedOffAt: Date = Date()
    ) {
        self.agent = agent
        self.localSessionId = localSessionId
        self.localBlockId = localBlockId
        self.remoteSessionId = remoteSessionId
        self.remoteBlockId = remoteBlockId
        self.cwd = cwd
        self.repoRoot = repoRoot
        self.gitAnchor = gitAnchor
        self.agentSessionId = agentSessionId
        self.transcriptPath = transcriptPath
        self.wasMidTurn = wasMidTurn
        self.handedOffAt = handedOffAt
    }
}

public struct HandoffState: Codable, Sendable, Equatable {
    public var active: Bool
    public var vmName: String
    public var rexHostLabel: String
    public var sshHost: String
    public var handedOffAt: Date
    public var sessions: [HandedOffSession]

    public init(
        active: Bool,
        vmName: String,
        rexHostLabel: String,
        sshHost: String,
        handedOffAt: Date = Date(),
        sessions: [HandedOffSession]
    ) {
        self.active = active
        self.vmName = vmName
        self.rexHostLabel = rexHostLabel
        self.sshHost = sshHost
        self.handedOffAt = handedOffAt
        self.sessions = sessions
    }

    public static var stateURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/state/corona/state.json")
    }

    public static func load(from url: URL = stateURL) -> HandoffState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(HandoffState.self, from: data)
    }

    public func save(to url: URL = Self.stateURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
    }

    public static func clear(at url: URL = stateURL) {
        try? FileManager.default.removeItem(at: url)
    }
}
