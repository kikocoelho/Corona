import Foundation

public enum CloudSleepMode: String, Codable, Sendable, CaseIterable {
    /// Cold snapshot to disk (`boxd machine hibernate`). Lowest idle cost (~$0 compute), ~2–4s wake.
    case hibernate
    /// Warm memory freeze (`boxd machine pause`). Sub-millisecond resume, slightly higher idle cost.
    case pause
}

public struct CoronaConfig: Codable, Sendable, Equatable {
    /// Boxd machine name (e.g. "boxd-rex").
    public var vmName: String
    /// Host label registered in `rex hosts` (e.g. "boxd-rex").
    public var rexHostLabel: String
    /// SSH host alias from ~/.ssh/config (e.g. "boxd-rex.nyc.boxd").
    public var sshHost: String
    /// Absolute path to the `rex` CLI binary (auto-detected if empty).
    public var rexBinaryPath: String
    /// Absolute path to the `boxd` CLI binary (auto-detected if empty).
    public var boxdBinaryPath: String
    /// Lid angle (degrees) below which closing triggers automatic handoff.
    public var closeAngleThreshold: Double
    /// Lid angle (degrees) above which opening triggers automatic pull-back.
    public var openAngleThreshold: Double
    /// Debounce duration (ms) below close threshold before handoff starts.
    public var debounceMs: Int
    /// How to sleep the Boxd VM after pulling work back.
    public var sleepMode: CloudSleepMode
    /// Skip automatic lid-close handoff when an external display is connected (docked clamshell mode).
    public var ignoreWithExternalDisplay: Bool
    /// When true, automatic lid-close handoff only wakes the cloud VM if an agent is actively busy/mid-turn.
    public var onlyHandOffBusyAgents: Bool
    /// Automatically fast-forward / apply cloud branch when local repo was untouched while away.
    public var autoApplyWhenClean: Bool
    /// Prompt injected when resuming an agent that appeared mid-turn at handoff.
    public var continuationPrompt: String
    /// Additional rsync --exclude patterns (`.env*` and `.git/index.lock` are always excluded).
    public var extraRsyncExcludes: [String]
    /// Maximum seconds to hold macOS sleep while handoff executes (kernel ceiling is ~30s).
    public var maxSleepHoldSeconds: Double

    public static let defaultRexBinaryPath =
        "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"

    public static var `default`: CoronaConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return CoronaConfig(
            vmName: "boxd-rex",
            rexHostLabel: "boxd-rex",
            sshHost: "boxd-rex.nyc.boxd",
            rexBinaryPath: defaultRexBinaryPath,
            boxdBinaryPath: "\(home)/.local/bin/boxd",
            closeAngleThreshold: 45.0,
            openAngleThreshold: 60.0,
            debounceMs: 300,
            sleepMode: .hibernate,
            ignoreWithExternalDisplay: true,
            onlyHandOffBusyAgents: true,
            autoApplyWhenClean: true,
            continuationPrompt: "Continue where we left off — my MacBook lid closed and handed this session over to boxd-rex.",
            extraRsyncExcludes: ["node_modules", ".next", "target", ".build", ".venv", "__pycache__"],
            maxSleepHoldSeconds: 25.0
        )
    }

    public init(
        vmName: String,
        rexHostLabel: String,
        sshHost: String,
        rexBinaryPath: String,
        boxdBinaryPath: String,
        closeAngleThreshold: Double,
        openAngleThreshold: Double,
        debounceMs: Int,
        sleepMode: CloudSleepMode,
        ignoreWithExternalDisplay: Bool,
        onlyHandOffBusyAgents: Bool = true,
        autoApplyWhenClean: Bool,
        continuationPrompt: String,
        extraRsyncExcludes: [String],
        maxSleepHoldSeconds: Double
    ) {
        self.vmName = vmName
        self.rexHostLabel = rexHostLabel
        self.sshHost = sshHost
        self.rexBinaryPath = rexBinaryPath
        self.boxdBinaryPath = boxdBinaryPath
        self.closeAngleThreshold = closeAngleThreshold
        self.openAngleThreshold = openAngleThreshold
        self.debounceMs = debounceMs
        self.sleepMode = sleepMode
        self.ignoreWithExternalDisplay = ignoreWithExternalDisplay
        self.onlyHandOffBusyAgents = onlyHandOffBusyAgents
        self.autoApplyWhenClean = autoApplyWhenClean
        self.continuationPrompt = continuationPrompt
        self.extraRsyncExcludes = extraRsyncExcludes
        self.maxSleepHoldSeconds = maxSleepHoldSeconds
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CoronaConfig.default
        self.vmName = try c.decodeIfPresent(String.self, forKey: .vmName) ?? d.vmName
        self.rexHostLabel = try c.decodeIfPresent(String.self, forKey: .rexHostLabel) ?? d.rexHostLabel
        self.sshHost = try c.decodeIfPresent(String.self, forKey: .sshHost) ?? d.sshHost
        self.rexBinaryPath = try c.decodeIfPresent(String.self, forKey: .rexBinaryPath) ?? d.rexBinaryPath
        self.boxdBinaryPath = try c.decodeIfPresent(String.self, forKey: .boxdBinaryPath) ?? d.boxdBinaryPath
        self.closeAngleThreshold = try c.decodeIfPresent(Double.self, forKey: .closeAngleThreshold) ?? d.closeAngleThreshold
        self.openAngleThreshold = try c.decodeIfPresent(Double.self, forKey: .openAngleThreshold) ?? d.openAngleThreshold
        self.debounceMs = try c.decodeIfPresent(Int.self, forKey: .debounceMs) ?? d.debounceMs
        self.sleepMode = try c.decodeIfPresent(CloudSleepMode.self, forKey: .sleepMode) ?? d.sleepMode
        self.ignoreWithExternalDisplay = try c.decodeIfPresent(Bool.self, forKey: .ignoreWithExternalDisplay) ?? d.ignoreWithExternalDisplay
        self.onlyHandOffBusyAgents = try c.decodeIfPresent(Bool.self, forKey: .onlyHandOffBusyAgents) ?? d.onlyHandOffBusyAgents
        self.autoApplyWhenClean = try c.decodeIfPresent(Bool.self, forKey: .autoApplyWhenClean) ?? d.autoApplyWhenClean
        self.continuationPrompt = try c.decodeIfPresent(String.self, forKey: .continuationPrompt) ?? d.continuationPrompt
        self.extraRsyncExcludes = try c.decodeIfPresent([String].self, forKey: .extraRsyncExcludes) ?? d.extraRsyncExcludes
        self.maxSleepHoldSeconds = try c.decodeIfPresent(Double.self, forKey: .maxSleepHoldSeconds) ?? d.maxSleepHoldSeconds
    }

    public static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/corona/config.json")
    }

    public static func load(from url: URL = configURL) -> CoronaConfig {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(CoronaConfig.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    public func save(to url: URL = Self.configURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
    }

    public func resolvedRexBinary() -> String {
        if !rexBinaryPath.isEmpty, FileManager.default.isExecutableFile(atPath: rexBinaryPath) {
            return rexBinaryPath
        }
        let candidates = [
            Self.defaultRexBinaryPath,
            "/opt/homebrew/bin/rex",
            "/usr/local/bin/rex",
            "\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin/rex",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return "rex"
    }

    public func resolvedBoxdBinary() -> String {
        if !boxdBinaryPath.isEmpty, FileManager.default.isExecutableFile(atPath: boxdBinaryPath) {
            return boxdBinaryPath
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/boxd",
            "/opt/homebrew/bin/boxd",
            "/usr/local/bin/boxd",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return "boxd"
    }
}
