import CryptoKit
import Foundation

public enum PullBackGitOutcome: Sendable, Equatable {
    case noRemoteChanges
    case appliedCleanly(branch: String)
    case keptOnBranch(branch: String, reason: String)
    case nonGitSynced
}

public struct GitSync: Sendable {
    public let runner: any ProcessRunning

    /// Shared SSH multiplexing options so repeated ssh / rsync / git-fetch calls reuse one
    /// TCP+TLS+SSH connection (~50ms per op instead of ~2.5s per handshake).
    public static let sshControlArgs: [String] = [
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=5",
        "-o", "StrictHostKeyChecking=accept-new",
        "-o", "ControlMaster=auto",
        "-o", "ControlPersist=120",
        "-o", "ControlPath=/tmp/corona-ssh-%C",
    ]

    public static var sshCommandString: String {
        (["ssh"] + sshControlArgs).joined(separator: " ")
    }

    public init(runner: any ProcessRunning = SystemProcessRunner()) {
        self.runner = runner
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func findRepoRoot(cwd: String) async -> String? {
        guard let res = try? await runner.run(
            "git",
            arguments: ["-C", cwd, "rev-parse", "--show-toplevel"],
            timeoutSeconds: 5
        ), res.succeeded else {
            return nil
        }
        let path = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    public func captureAnchor(repoRoot: String) async throws -> GitAnchor {
        let head = try await runner.runChecked(
            "git",
            arguments: ["-C", repoRoot, "rev-parse", "HEAD"],
            timeoutSeconds: 5
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        let branchRes = try await runner.run(
            "git",
            arguments: ["-C", repoRoot, "symbolic-ref", "--short", "HEAD"],
            timeoutSeconds: 5
        )
        let branch = branchRes.succeeded
            ? branchRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            : "detached-\(head.prefix(8))"

        let status = try await runner.runChecked(
            "git",
            arguments: ["-C", repoRoot, "status", "--porcelain"],
            timeoutSeconds: 10
        )
        let diff = try await runner.runChecked(
            "git",
            arguments: ["-C", repoRoot, "diff", "HEAD"],
            timeoutSeconds: 10
        )

        let fingerprint = Self.sha256Hex("\(head)\n---\n\(status)\n---\n\(diff)")
        return GitAnchor(
            repoRoot: repoRoot,
            branch: branch,
            headCommit: head,
            workingTreeHash: fingerprint,
            hadDirtyFiles: !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
    }

    /// Builds rsync arguments that sync tracked + untracked changes while keeping `.env*`
    /// and gitignored artifacts strictly on the Mac.
    public static func buildOutboundRsyncArgs(
        localDir: String,
        sshHost: String,
        remoteDir: String,
        extraExcludes: [String]
    ) -> [String] {
        let src = localDir.hasSuffix("/") ? localDir : localDir + "/"
        let dst = remoteDir.hasSuffix("/") ? remoteDir : remoteDir + "/"

        var args: [String] = [
            "-az",
            "-e", sshCommandString,
            "--delete",
            "--filter=:- .gitignore",
            "--exclude=.env",
            "--exclude=.env.*",
            "--exclude=.git/index.lock",
        ]
        for pattern in extraExcludes where !pattern.isEmpty {
            args.append("--exclude=\(pattern)")
        }
        args.append(src)
        args.append("\(sshHost):\(dst)")
        return args
    }

    public func syncDirectoryOutbound(
        localDir: String,
        sshHost: String,
        extraExcludes: [String]
    ) async throws {
        _ = try await runner.runChecked(
            "ssh",
            arguments: Self.sshControlArgs + [sshHost, "mkdir -p \(Self.shellQuote(localDir))"],
            timeoutSeconds: 15
        )
        let args = Self.buildOutboundRsyncArgs(
            localDir: localDir,
            sshHost: sshHost,
            remoteDir: localDir,
            extraExcludes: extraExcludes
        )
        _ = try await runner.runChecked("rsync", arguments: args, timeoutSeconds: 60)
    }

    public func syncFileOutbound(localFile: String, sshHost: String) async throws {
        let parent = URL(fileURLWithPath: localFile).deletingLastPathComponent().path
        _ = try await runner.runChecked(
            "ssh",
            arguments: Self.sshControlArgs + [sshHost, "mkdir -p \(Self.shellQuote(parent))"],
            timeoutSeconds: 15
        )
        _ = try await runner.runChecked(
            "rsync",
            arguments: ["-az", "-e", Self.sshCommandString, localFile, "\(sshHost):\(localFile)"],
            timeoutSeconds: 20
        )
    }

    public func syncFileInbound(remoteFile: String, sshHost: String) async throws {
        let parent = URL(fileURLWithPath: remoteFile).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        _ = try await runner.runChecked(
            "rsync",
            arguments: ["-az", "-e", Self.sshCommandString, "\(sshHost):\(remoteFile)", remoteFile],
            timeoutSeconds: 20
        )
    }

    /// Commits any cloud-side edits onto a fresh `lid-handoff/<timestamp>` branch on `boxd-rex`.
    /// Returns nil if the remote repo has no changes relative to `anchor.headCommit`.
    public func commitRemoteChanges(
        sshHost: String,
        repoRoot: String,
        anchor: GitAnchor,
        branchSuffix: String
    ) async throws -> String? {
        let branchName = "lid-handoff/\(branchSuffix)"
        let qRepo = Self.shellQuote(repoRoot)
        let qBranch = Self.shellQuote(branchName)
        let qAnchorHead = Self.shellQuote(anchor.headCommit)

        let script = """
        set -e
        cd \(qRepo)
        DIRTY=$(git status --porcelain)
        CUR_HEAD=$(git rev-parse HEAD)
        if [ -z "$DIRTY" ] && [ "$CUR_HEAD" = \(qAnchorHead) ]; then
            echo "CORONA_NO_CHANGES"
            exit 0
        fi
        git checkout -B \(qBranch)
        if [ -n "$DIRTY" ]; then
            git add -A -- . ':!.env' ':!.env.*'
            if ! git diff --cached --quiet; then
                git -c user.name="Corona Handoff" -c user.email="corona@local" \
                    commit -m "chore(corona): cloud handoff work from boxd-rex"
            fi
        fi
        echo "CORONA_BRANCH:\(branchName)"
        """

        let out = try await runner.runChecked("ssh", arguments: Self.sshControlArgs + [sshHost, script], timeoutSeconds: 30)
        if out.contains("CORONA_NO_CHANGES") {
            return nil
        }
        return branchName
    }

    /// Fetches the cloud branch safely into the local repo.
    /// Never overwrites local edits: applies automatically ONLY if local HEAD + working tree
    /// still match the exact lid-close anchor.
    public func pullRemoteBranch(
        sshHost: String,
        repoRoot: String,
        remoteBranch: String,
        anchor: GitAnchor,
        autoApplyWhenClean: Bool
    ) async throws -> PullBackGitOutcome {
        let remoteURL = "ssh://\(sshHost)\(repoRoot)"
        _ = try await runner.runChecked(
            "git",
            arguments: ["-C", repoRoot, "fetch", remoteURL, "\(remoteBranch):refs/heads/\(remoteBranch)"],
            environment: ["GIT_SSH_COMMAND": Self.sshCommandString],
            timeoutSeconds: 30
        )

        let currentAnchor = try await captureAnchor(repoRoot: repoRoot)
        let localUnchanged = (currentAnchor == anchor)

        guard autoApplyWhenClean else {
            return .keptOnBranch(branch: remoteBranch, reason: "autoApplyWhenClean is disabled")
        }
        guard localUnchanged else {
            return .keptOnBranch(
                branch: remoteBranch,
                reason: "Local edits detected since lid-close — preserved safely on \(remoteBranch)"
            )
        }
        guard !anchor.hadDirtyFiles else {
            return .keptOnBranch(
                branch: remoteBranch,
                reason: "Local tree had uncommitted changes at handoff — cloud work saved on \(remoteBranch) for clean merge"
            )
        }

        let ff = try await runner.run(
            "git",
            arguments: ["-C", repoRoot, "merge", "--ff-only", remoteBranch],
            timeoutSeconds: 15
        )
        if ff.succeeded {
            return .appliedCleanly(branch: remoteBranch)
        }
        return .keptOnBranch(
            branch: remoteBranch,
            reason: "Fast-forward not possible — review and merge \(remoteBranch)"
        )
    }
}
