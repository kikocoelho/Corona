import Foundation

public struct HandoffProgress: Sendable {
    public let elapsedSeconds: Double
    public let step: String
    public let detail: String

    public init(elapsedSeconds: Double, step: String, detail: String) {
        self.elapsedSeconds = elapsedSeconds
        self.step = step
        self.detail = detail
    }
}

public struct CoronaStatusSnapshot: Codable, Sendable {
    public let lidAngle: Double?
    public let hasExternalDisplay: Bool
    public let vmName: String
    public let vmStatus: String
    public let vmSize: String?
    public let localAgents: [LocalAgentSummary]
    public let activeHandoff: HandoffState?

    public struct LocalAgentSummary: Codable, Sendable {
        public let agent: AgentKind
        public let sessionLabel: String
        public let blockId: String
        public let cwd: String
        public let agentSessionId: String?
        public let isMidTurn: Bool
    }
}

public struct DoctorCheck: Sendable {
    public let name: String
    public let ok: Bool
    public let detail: String
    public let fixHint: String?
}

public struct HandOverResult: Sendable {
    public let dryRun: Bool
    public let elapsedSeconds: Double
    public let handedOffSessions: [HandedOffSession]
    public let skippedReason: String?
}

public struct PullBackResult: Sendable {
    public let dryRun: Bool
    public let elapsedSeconds: Double
    public let outcomes: [(session: HandedOffSession, gitOutcome: PullBackGitOutcome)]
    public let vmFinalStatus: String
}

public struct HandoffEngine: Sendable {
    public let config: CoronaConfig
    public let runner: any ProcessRunning
    public let rex: RexClient
    public let boxd: BoxdClient
    public let gitSync: GitSync
    public let stateURL: URL

    public init(
        config: CoronaConfig = .load(),
        runner: any ProcessRunning = SystemProcessRunner(),
        stateURL: URL = HandoffState.stateURL
    ) {
        self.config = config
        self.runner = runner
        self.rex = RexClient(binary: config.resolvedRexBinary(), runner: runner)
        self.boxd = BoxdClient(binary: config.resolvedBoxdBinary(), runner: runner)
        self.gitSync = GitSync(runner: runner)
        self.stateURL = stateURL
    }

    public func status(sensor: LidAngleSensor? = nil) async -> CoronaStatusSnapshot {
        let angle = sensor?.readAngle()
        let externalDisplay = DisplayDetector.hasExternalDisplay()

        async let vmInfoTask: BoxdMachineInfo? = try? await boxd.getMachine(config.vmName)
        async let agentsTask: [DiscoveredAgentPane] = (try? await rex.discoverActiveAgents()) ?? []

        let vmInfo = await vmInfoTask
        let agents = await agentsTask
        let activeState = HandoffState.load(from: stateURL)

        return CoronaStatusSnapshot(
            lidAngle: angle,
            hasExternalDisplay: externalDisplay,
            vmName: config.vmName,
            vmStatus: vmInfo?.status ?? "unreachable",
            vmSize: vmInfo?.size,
            localAgents: agents.map {
                .init(
                    agent: $0.agent,
                    sessionLabel: $0.sessionLabel,
                    blockId: $0.blockId,
                    cwd: $0.cwd,
                    agentSessionId: $0.agentSessionId,
                    isMidTurn: $0.isMidTurn
                )
            },
            activeHandoff: activeState
        )
    }

    public func doctor(fix: Bool = false) async -> [DoctorCheck] {
        var checks: [DoctorCheck] = []

        // 1. Lid sensor
        let sensor = LidAngleSensor()
        if let angle = sensor.readAngle() {
            checks.append(.init(
                name: "Lid angle sensor",
                ok: true,
                detail: String(format: "Available (current angle: %.0f°)", angle),
                fixHint: nil
            ))
        } else {
            checks.append(.init(
                name: "Lid angle sensor",
                ok: false,
                detail: "Not detected on this Mac (manual 'Hand over now' still works)",
                fixHint: nil
            ))
        }
        sensor.close()

        // 2. Rex CLI & local server
        let rexBin = config.resolvedRexBinary()
        let rexOk = (try? await rex.listSessions()) != nil
        checks.append(.init(
            name: "Local Rex server",
            ok: rexOk,
            detail: rexOk ? "Connected via \(rexBin)" : "Cannot reach local Rex server (\(rexBin))",
            fixHint: rexOk ? nil : "Open Rex.app to start the local Rex server."
        ))

        // 3. Boxd CLI & VM
        let vmInfo = try? await boxd.getMachine(config.vmName)
        checks.append(.init(
            name: "Boxd VM (\(config.vmName))",
            ok: vmInfo != nil,
            detail: vmInfo.map { "\($0.status) · \($0.size ?? "") · \($0.ssh ?? config.sshHost)" }
                ?? "Not found or boxd CLI not authenticated",
            fixHint: vmInfo == nil ? "Run `boxd auth login` and verify `boxd machine list`." : nil
        ))

        // 4. Rex host registration for boxd-rex
        let hosts = (try? await rex.listHosts()) ?? []
        var hostRegistered = hosts.contains { $0.host.label == config.rexHostLabel }
        if !hostRegistered && fix && rexOk {
            try? await rex.addHost(label: config.rexHostLabel, endpoint: "ssh://\(config.sshHost)")
            let refreshed = (try? await rex.listHosts()) ?? []
            hostRegistered = refreshed.contains { $0.host.label == config.rexHostLabel }
        }
        checks.append(.init(
            name: "Rex remote host (\(config.rexHostLabel))",
            ok: hostRegistered,
            detail: hostRegistered
                ? "Registered -> ssh://\(config.sshHost)"
                : "Not registered in `rex hosts`",
            fixHint: hostRegistered
                ? nil
                : "\"\(rexBin)\" hosts add \(config.rexHostLabel) ssh://\(config.sshHost)"
        ))

        // 5. Optional path-mirror symlink check (only wakes VM if --fix is explicitly passed, or checks if already running)
        let localHome = FileManager.default.homeDirectoryForCurrentUser.path
        if vmInfo?.status == "running" || fix {
            if vmInfo?.status != "running", fix {
                _ = try? await boxd.ensureRunning(config.vmName)
                try? await boxd.waitForSSH(sshHost: config.sshHost, timeoutSeconds: 20)
            }
            let checkCmd = "test -e \(GitSync.shellQuote(localHome)) && echo OK || echo MISSING"
            var symlinkOk = (try? await runner.run("ssh", arguments: ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5", config.sshHost, checkCmd], timeoutSeconds: 10))
                .map { $0.succeeded && $0.stdout.contains("OK") } ?? false

            if !symlinkOk && fix {
                let parentDir = URL(fileURLWithPath: localHome).deletingLastPathComponent().path
                let createCmd = "sudo mkdir -p \(GitSync.shellQuote(parentDir)) && sudo ln -sfn \"$HOME\" \(GitSync.shellQuote(localHome))"
                _ = try? await runner.run("ssh", arguments: ["-o", "BatchMode=yes", config.sshHost, createCmd], timeoutSeconds: 15)
                symlinkOk = (try? await runner.run("ssh", arguments: ["-o", "BatchMode=yes", config.sshHost, checkCmd], timeoutSeconds: 10))
                    .map { $0.succeeded && $0.stdout.contains("OK") } ?? false
            }

            checks.append(.init(
                name: "Path-mirror symlink (\(localHome))",
                ok: symlinkOk,
                detail: symlinkOk
                    ? "\(localHome) -> /home/boxd present (Claude/Codex JSONL resumes verbatim)"
                    : "Missing on \(config.vmName)",
                fixHint: symlinkOk
                    ? nil
                    : "ssh \(config.sshHost) 'sudo mkdir -p /Users && sudo ln -sfn \"$HOME\" \(localHome)'"
            ))
        } else {
            checks.append(.init(
                name: "Path-mirror symlink (\(localHome))",
                ok: true,
                detail: "Skipped while \(config.vmName) is \(vmInfo?.status ?? "asleep") (run `corona doctor --fix` to wake & verify)",
                fixHint: nil
            ))
        }

        return checks
    }

    /// Filters discovered panes by optional session label/ID and busy-only preference.
    public static func filterDiscoveries(
        _ panes: [DiscoveredAgentPane],
        sessionFilter: String? = nil,
        onlyBusy: Bool = false
    ) -> [DiscoveredAgentPane] {
        var result = panes
        if let filter = sessionFilter, !filter.isEmpty {
            result = result.filter { $0.sessionId == filter || $0.sessionLabel == filter }
        }
        if onlyBusy {
            result = result.filter { $0.isMidTurn }
        }
        return result
    }

    /// Hands off active AI coding agent panes in local Rex to `boxd-rex`.
    /// Pass `sessionFilter` (session ID or label) to target a single Rex session.
    /// Pass `onlyBusy: true` (used on automatic lid-close when configured) to skip idle prompts.
    public func handOver(
        dryRun: Bool = false,
        sessionFilter: String? = nil,
        onlyBusy: Bool = false,
        onProgress: (@Sendable (HandoffProgress) -> Void)? = nil
    ) async throws -> HandOverResult {
        let started = Date()
        func emit(_ step: String, _ detail: String) {
            onProgress?(HandoffProgress(
                elapsedSeconds: Date().timeIntervalSince(started),
                step: step,
                detail: detail
            ))
        }

        if let existing = HandoffState.load(from: stateURL), existing.active {
            return HandOverResult(
                dryRun: dryRun,
                elapsedSeconds: Date().timeIntervalSince(started),
                handedOffSessions: existing.sessions,
                skippedReason: "Handoff already active on \(existing.vmName) (\(existing.sessions.count) session(s))."
            )
        }

        emit("Discover", "Scanning local Rex panes for active agents…")
        let allDiscovered = try await rex.discoverActiveAgents()
        let sessionMatched = Self.filterDiscoveries(allDiscovered, sessionFilter: sessionFilter, onlyBusy: false)
        let discovered = Self.filterDiscoveries(sessionMatched, sessionFilter: nil, onlyBusy: onlyBusy)
        guard !discovered.isEmpty else {
            let reason: String
            if onlyBusy && !sessionMatched.isEmpty {
                reason = "All \(sessionMatched.count) local Rex agent(s) are idle — skipping wake."
            } else if let filter = sessionFilter {
                reason = "No active agent panes found in Rex session '\(filter)'."
            } else {
                reason = "No active Antigravity/Claude/Codex/Gemini/OpenCode panes found in local Rex."
            }
            return HandOverResult(
                dryRun: dryRun,
                elapsedSeconds: Date().timeIntervalSince(started),
                handedOffSessions: [],
                skippedReason: reason
            )
        }

        emit("Discover", "Found \(discovered.count) active agent pane(s): " +
            discovered.map { "\($0.agent.displayName) in \(URL(fileURLWithPath: $0.cwd).lastPathComponent)" }.joined(separator: ", "))

        if dryRun {
            let preview = discovered.map { pane in
                HandedOffSession(
                    agent: pane.agent,
                    localSessionId: pane.sessionId,
                    localBlockId: pane.blockId,
                    remoteSessionId: "dry-run-session",
                    remoteBlockId: "dry-run-block",
                    cwd: pane.cwd,
                    repoRoot: nil,
                    gitAnchor: nil,
                    agentSessionId: pane.agentSessionId,
                    transcriptPath: pane.transcriptPath,
                    wasMidTurn: pane.isMidTurn
                )
            }
            return HandOverResult(
                dryRun: true,
                elapsedSeconds: Date().timeIntervalSince(started),
                handedOffSessions: preview,
                skippedReason: nil
            )
        }

        // Wake boxd-rex and verify SSH first so we can check which agent CLIs are installed remotely
        // before interrupting any local agent pane.
        emit("Wake VM", "Waking \(config.vmName)…")
        _ = try await self.boxd.ensureRunning(self.config.vmName)
        try await self.boxd.waitForSSH(sshHost: self.config.sshHost, timeoutSeconds: 20)
        emit("Wake VM", "\(config.vmName) awake and answering SSH")

        // Batch remote preflight in ONE multiplexed SSH call:
        // 1) ensure /Users/<user> -> $HOME symlink exists
        // 2) check which discovered agent binaries are installed on boxd-rex
        let localHome = FileManager.default.homeDirectoryForCurrentUser.path
        let parentDir = URL(fileURLWithPath: localHome).deletingLastPathComponent().path
        let uniqueBins = Array(Set(discovered.map { $0.agent.rawValue })).sorted()
        let binChecks = uniqueBins.map { bin in
            "command -v \(GitSync.shellQuote(bin)) >/dev/null 2>&1 && echo BIN_OK:\(bin) || true"
        }.joined(separator: "; ")

        let preflightScript = """
        test -e \(GitSync.shellQuote(localHome)) || (sudo mkdir -p \(GitSync.shellQuote(parentDir)) && sudo ln -sfn "$HOME" \(GitSync.shellQuote(localHome))) || true
        \(binChecks)
        """
        let preflightRes = try? await runner.run(
            "ssh",
            arguments: GitSync.sshControlArgs + [config.sshHost, preflightScript],
            timeoutSeconds: 12
        )
        var availableBins = Set<String>()
        if let out = preflightRes?.stdout {
            for line in out.split(separator: "\n") where line.hasPrefix("BIN_OK:") {
                availableBins.insert(String(line.dropFirst("BIN_OK:".count)).trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        var eligible: [DiscoveredAgentPane] = []
        for pane in discovered {
            if availableBins.contains(pane.agent.rawValue) {
                eligible.append(pane)
            } else {
                emit("Skip", "\(pane.agent.displayName): '\(pane.agent.rawValue)' is not installed on \(config.vmName) — keeping local pane untouched")
            }
        }

        guard !eligible.isEmpty else {
            return HandOverResult(
                dryRun: false,
                elapsedSeconds: Date().timeIntervalSince(started),
                handedOffSessions: [],
                skippedReason: "None of the discovered local agents (\(uniqueBins.joined(separator: ", "))) are installed on \(config.vmName)."
            )
        }

        // Capture git anchors & cleanly exit eligible local agents so transcripts flush to disk.
        var anchors: [String: (repoRoot: String?, anchor: GitAnchor?)] = [:]
        for pane in eligible {
            let repoRoot = await gitSync.findRepoRoot(cwd: pane.cwd)
            let anchor: GitAnchor?
            if let repoRoot {
                anchor = try? await gitSync.captureAnchor(repoRoot: repoRoot)
            } else {
                anchor = nil
            }
            anchors[pane.blockId] = (repoRoot, anchor)

            // Interrupt any active turn and exit the local TUI cleanly so JSONL flushes.
            if pane.isMidTurn {
                try? await rex.sendKey(sessionId: pane.sessionId, blockId: pane.blockId, key: "escape")
                try? await Task.sleep(for: .milliseconds(350))
            }
            if pane.agent == .claude {
                try? await rex.sendText(sessionId: pane.sessionId, blockId: pane.blockId, text: "/exit", submit: true)
                try? await Task.sleep(for: .milliseconds(350))
            } else {
                try? await rex.sendKey(sessionId: pane.sessionId, blockId: pane.blockId, key: "ctrl+c")
                try? await Task.sleep(for: .milliseconds(200))
                try? await rex.sendKey(sessionId: pane.sessionId, blockId: pane.blockId, key: "ctrl+c")
                try? await Task.sleep(for: .milliseconds(200))
                try? await rex.sendKey(sessionId: pane.sessionId, blockId: pane.blockId, key: "ctrl+d")
            }
        }

        // Sync unique project directories (never rsync ~ or /) + agent transcripts/conversations.
        var syncedDirs = Set<String>()
        var claudeTrustPaths = Set<String>()
        for pane in eligible {
            let syncDir = anchors[pane.blockId]?.repoRoot ?? pane.cwd
            if pane.agent == .claude {
                claudeTrustPaths.insert(pane.cwd)
                claudeTrustPaths.insert(syncDir)
            }
            let isSafeProjectDir = Self.isSafeWorkspaceToSync(path: syncDir, homePath: localHome)
            if isSafeProjectDir && !syncedDirs.contains(syncDir) {
                emit("Sync files", "Syncing \(URL(fileURLWithPath: syncDir).lastPathComponent) (excluding .env & gitignored)…")
                try await gitSync.syncDirectoryOutbound(
                    localDir: syncDir,
                    sshHost: config.sshHost,
                    extraExcludes: config.extraRsyncExcludes
                )
                syncedDirs.insert(syncDir)
            } else if !isSafeProjectDir {
                emit("Sync files", "Skipping workspace rsync for \(syncDir) (home/root guard) — syncing conversation only")
            }

            if let transcript = pane.transcriptPath, FileManager.default.fileExists(atPath: transcript) {
                emit("Sync session", "Uploading \(pane.agent.displayName) transcript…")
                try await gitSync.syncFileOutbound(localFile: transcript, sshHost: config.sshHost)
                if pane.agent == .agy {
                    // Also sync SQLite WAL/SHM sidecars and brain artifacts dir if present.
                    for suffix in ["-wal", "-shm"] {
                        let sidecar = transcript + suffix
                        if FileManager.default.fileExists(atPath: sidecar) {
                            try? await gitSync.syncFileOutbound(localFile: sidecar, sshHost: config.sshHost)
                        }
                    }
                    if let sid = pane.agentSessionId {
                        let brainDir = "\(localHome)/.gemini/antigravity-cli/brain/\(sid)"
                        if FileManager.default.fileExists(atPath: brainDir) {
                            try? await gitSync.syncDirectoryOutbound(
                                localDir: brainDir,
                                sshHost: config.sshHost,
                                extraExcludes: []
                            )
                        }
                    }
                }
            }
        }

        // Pre-trust synced project paths in remote ~/.claude.json so Claude Code never stalls
        // on the interactive "Do you trust this folder?" dialog while the MacBook sleeps.
        if !claudeTrustPaths.isEmpty {
            let pathsJSON = (try? String(data: JSONEncoder().encode(Array(claudeTrustPaths)), encoding: .utf8)) ?? "[]"
            let trustScript = """
            python3 - <<'PY'
            import json, os
            cfg_path = os.path.expanduser("~/.claude.json")
            data = {}
            if os.path.exists(cfg_path):
                try:
                    with open(cfg_path) as f:
                        data = json.load(f)
                except Exception:
                    data = {}
            projects = data.setdefault("projects", {})
            for p in \(pathsJSON):
                for candidate in {p, os.path.realpath(p)}:
                    entry = projects.setdefault(candidate, {})
                    entry["hasTrustDialogAccepted"] = True
            with open(cfg_path, "w") as f:
                json.dump(data, f, indent=2)
            PY
            """
            _ = try? await runner.run("ssh", arguments: GitSync.sshControlArgs + [config.sshHost, trustScript], timeoutSeconds: 10)
        }

        // Launch resumed agent(s) inside remote Rex server on boxd-rex.
        let remoteRex = rex.forHost(config.rexHostLabel)
        var handedOff: [HandedOffSession] = []

        for pane in eligible {
            let folderName = URL(fileURLWithPath: pane.cwd).lastPathComponent
            let remoteLabel = "corona-\(folderName)"
            emit("Resume cloud", "Starting \(pane.agent.displayName) in Rex on \(config.vmName)…")

            let created = try await remoteRex.createSession(label: remoteLabel, cwd: pane.cwd)
            let cmd = pane.agent.resumeCommand(sessionId: pane.agentSessionId)
            let remoteBlockId = try await remoteRex.runInSession(
                sessionId: created.sessionId,
                cwd: pane.cwd,
                label: pane.agent.displayName,
                command: cmd
            )

            // If the agent was mid-turn when the lid closed, nudge it to keep going once the TUI settles.
            if pane.isMidTurn && !config.continuationPrompt.isEmpty {
                try? await Task.sleep(for: .milliseconds(900))
                try? await remoteRex.sendText(
                    sessionId: created.sessionId,
                    blockId: remoteBlockId,
                    text: config.continuationPrompt,
                    submit: true
                )
            }

            let meta = anchors[pane.blockId]
            handedOff.append(HandedOffSession(
                agent: pane.agent,
                localSessionId: pane.sessionId,
                localBlockId: pane.blockId,
                remoteSessionId: created.sessionId,
                remoteBlockId: remoteBlockId,
                cwd: pane.cwd,
                repoRoot: meta?.repoRoot,
                gitAnchor: meta?.anchor,
                agentSessionId: pane.agentSessionId,
                transcriptPath: pane.transcriptPath,
                wasMidTurn: pane.isMidTurn
            ))
        }

        let state = HandoffState(
            active: true,
            vmName: config.vmName,
            rexHostLabel: config.rexHostLabel,
            sshHost: config.sshHost,
            sessions: handedOff
        )
        try state.save(to: stateURL)

        emit("Done", "Handed off \(handedOff.count) session(s) to \(config.vmName). Safe to sleep.")
        return HandOverResult(
            dryRun: false,
            elapsedSeconds: Date().timeIntervalSince(started),
            handedOffSessions: handedOff,
            skippedReason: nil
        )
    }

    /// Pulls work & updated transcripts back from `boxd-rex`, resumes locally in Rex,
    /// and hibernates (or pauses) the VM to stop billing.
    public func pullBack(
        dryRun: Bool = false,
        keepAwake: Bool = false,
        noApply: Bool = false,
        onProgress: (@Sendable (HandoffProgress) -> Void)? = nil
    ) async throws -> PullBackResult {
        let started = Date()
        func emit(_ step: String, _ detail: String) {
            onProgress?(HandoffProgress(
                elapsedSeconds: Date().timeIntervalSince(started),
                step: step,
                detail: detail
            ))
        }

        guard let state = HandoffState.load(from: stateURL), state.active else {
            return PullBackResult(
                dryRun: dryRun,
                elapsedSeconds: Date().timeIntervalSince(started),
                outcomes: [],
                vmFinalStatus: "no-active-handoff"
            )
        }

        if dryRun {
            return PullBackResult(
                dryRun: true,
                elapsedSeconds: Date().timeIntervalSince(started),
                outcomes: state.sessions.map { ($0, .noRemoteChanges) },
                vmFinalStatus: "dry-run"
            )
        }

        emit("Reconnect", "Checking \(state.vmName) connectivity…")
        _ = try await boxd.ensureRunning(state.vmName)
        try await boxd.waitForSSH(sshHost: state.sshHost, timeoutSeconds: 20)

        let remoteRex = rex.forHost(state.rexHostLabel)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())

        var outcomes: [(session: HandedOffSession, gitOutcome: PullBackGitOutcome)] = []

        for session in state.sessions {
            // 1. Gracefully stop remote agent so final transcript lines flush to disk.
            emit("Stop remote", "Flushing \(session.agent.displayName) on \(state.vmName)…")
            try? await remoteRex.sendKey(sessionId: session.remoteSessionId, blockId: session.remoteBlockId, key: "escape")
            try? await Task.sleep(for: .milliseconds(250))
            if session.agent == .claude {
                try? await remoteRex.sendText(sessionId: session.remoteSessionId, blockId: session.remoteBlockId, text: "/exit", submit: true)
            } else {
                try? await remoteRex.sendKey(sessionId: session.remoteSessionId, blockId: session.remoteBlockId, key: "ctrl+c")
                try? await Task.sleep(for: .milliseconds(200))
                try? await remoteRex.sendKey(sessionId: session.remoteSessionId, blockId: session.remoteBlockId, key: "ctrl+d")
            }
            try? await Task.sleep(for: .milliseconds(350))

            // 2. Pull code changes safely onto their own git branch.
            var gitOutcome: PullBackGitOutcome = .noRemoteChanges
            if let repoRoot = session.repoRoot, let anchor = session.gitAnchor {
                emit("Sync files", "Capturing cloud edits from \(URL(fileURLWithPath: repoRoot).lastPathComponent)…")
                if let remoteBranch = try await gitSync.commitRemoteChanges(
                    sshHost: state.sshHost,
                    repoRoot: repoRoot,
                    anchor: anchor,
                    branchSuffix: stamp
                ) {
                    gitOutcome = try await gitSync.pullRemoteBranch(
                        sshHost: state.sshHost,
                        repoRoot: repoRoot,
                        remoteBranch: remoteBranch,
                        anchor: anchor,
                        autoApplyWhenClean: !noApply && config.autoApplyWhenClean
                    )
                }
            } else {
                gitOutcome = .nonGitSynced
            }

            // 3. Pull updated transcript back.
            if let transcript = session.transcriptPath {
                emit("Sync session", "Downloading updated \(session.agent.displayName) transcript…")
                try? await gitSync.syncFileInbound(remoteFile: transcript, sshHost: state.sshHost)
                if session.agent == .agy {
                    for suffix in ["-wal", "-shm"] {
                        try? await gitSync.syncFileInbound(remoteFile: transcript + suffix, sshHost: state.sshHost)
                    }
                    if let sid = session.agentSessionId {
                        let localHome = FileManager.default.homeDirectoryForCurrentUser.path
                        let brainDir = "\(localHome)/.gemini/antigravity-cli/brain/\(sid)"
                        let dst = brainDir.hasSuffix("/") ? brainDir : brainDir + "/"
                        _ = try? await runner.run(
                            "rsync",
                            arguments: ["-az", "-e", GitSync.sshCommandString, "\(state.sshHost):\(dst)", dst],
                            timeoutSeconds: 30
                        )
                    }
                }
            }

            // 4. Resume locally in the original Rex pane (or a fresh tab if the old pane closed).
            emit("Resume local", "Resuming \(session.agent.displayName) in local Rex…")
            let resumeCmd = session.agent.resumeCommand(sessionId: session.agentSessionId)
            let cmdLine = resumeCmd.map(GitSync.shellQuote).joined(separator: " ")
            let sentToOriginal = (try? await rex.sendText(
                sessionId: session.localSessionId,
                blockId: session.localBlockId,
                text: cmdLine,
                submit: true
            )) != nil

            if !sentToOriginal {
                _ = try? await rex.runInSession(
                    sessionId: session.localSessionId,
                    cwd: session.cwd,
                    label: session.agent.displayName,
                    command: resumeCmd
                )
            }

            // 5. Clean up temporary remote Rex session.
            try? await remoteRex.killSession(session.remoteSessionId)
            outcomes.append((session, gitOutcome))
        }

        HandoffState.clear(at: stateURL)

        var vmFinalStatus = "running"
        if !keepAwake {
            emit("Sleep VM", "Putting \(state.vmName) into \(config.sleepMode.rawValue)…")
            let sleepResp = try await boxd.sleep(state.vmName, mode: config.sleepMode)
            vmFinalStatus = sleepResp.status
        }

        emit("Done", "Back on this Mac. \(state.vmName) is \(vmFinalStatus).")
        return PullBackResult(
            dryRun: false,
            elapsedSeconds: Date().timeIntervalSince(started),
            outcomes: outcomes,
            vmFinalStatus: vmFinalStatus
        )
    }

    /// Prevents accidentally running `rsync --delete` against `/` or the entire home directory `~`.
    public static func isSafeWorkspaceToSync(path: String, homePath: String) -> Bool {
        let normPath = URL(fileURLWithPath: path).standardizedFileURL.path
        let normHome = URL(fileURLWithPath: homePath).standardizedFileURL.path
        let blocked = Set(["/", "/Users", "/home", "/tmp", "/var", normHome])
        return !blocked.contains(normPath)
    }
}
