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
            autoApplyWhenClean: true,
            continuationPrompt: "Continue where we left off — my MacBook lid closed and handed this session over to boxd-rex.",
            extraRsyncExcludes: ["node_modules", ".next", "target", ".build", ".venv", "__pycache__"],
            maxSleepHoldSeconds: 25.0
        )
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
