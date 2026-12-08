import CoronaCore
import Foundation
import Testing

@Suite("CoronaCore")
struct CoronaCoreTests {
    @Test("Lid trigger state machine respects debounce, hysteresis, and external display guard")
    func lidTriggerStateMachine() {
        var machine = LidTriggerStateMachine(
            closeThreshold: 45,
            openThreshold: 60,
            debounceSeconds: 0.3,
            ignoreWithExternalDisplay: true
        )
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Open lid does nothing.
        #expect(machine.update(angle: 112, now: t0) == .none)

        // Dropping below 45° starts debounce timer, does not fire immediately.
        #expect(machine.update(angle: 40, now: t0.addingTimeInterval(0.1)) == .none)

        // Still within 300ms debounce window.
        #expect(machine.update(angle: 35, now: t0.addingTimeInterval(0.35)) == .none)

        // Past 300ms below 45° -> fires handover once.
        #expect(machine.update(angle: 30, now: t0.addingTimeInterval(0.45)) == .triggerHandOver)
        #expect(machine.isHandedOff == true)

        // Stays handed off even while lid bounces between 0° and 59° (hysteresis).
        #expect(machine.update(angle: 10, now: t0.addingTimeInterval(1.0)) == .none)
        #expect(machine.update(angle: 55, now: t0.addingTimeInterval(2.0)) == .none)

        // Opens past 60° -> fires pull-back.
        #expect(machine.update(angle: 65, now: t0.addingTimeInterval(3.0)) == .triggerPullBack)
        #expect(machine.isHandedOff == false)

        // External display blocks automatic lid-close trigger.
        #expect(machine.update(angle: 20, now: t0.addingTimeInterval(4.0), hasExternalDisplay: true) == .none)
        #expect(machine.update(angle: 10, now: t0.addingTimeInterval(5.0), hasExternalDisplay: true) == .none)
        #expect(machine.isHandedOff == false)
    }

    @Test("Claude encoded project directory matches Claude Code convention")
    func claudeEncodedDir() {
        #expect(
            RexClient.claudeEncodedProjectDir(for: "/Users/kikocoelho/conductor/repos/Corona")
                == "-Users-kikocoelho-conductor-repos-Corona"
        )
        #expect(
            RexClient.claudeEncodedProjectDir(for: "/Users/kikocoelho/my_app.v2/")
                == "-Users-kikocoelho-my-app-v2"
        )
    }

    @Test("Rex agent detector identifies Antigravity CLI, Claude, Codex, Gemini, and ignores plain shells")
    func detectAgentFromProcess() {
        let agyProc = RexProcessInfo(
            foreground: .init(pid: 100, name: "agy", path: "/Users/kikocoelho/.local/bin/agy", invokedPath: "/Users/kikocoelho/.local/bin/agy", argv0: "agy", cwd: "/Users/kikocoelho"),
            child: nil, ancestors: nil, home: "/Users/kikocoelho"
        )
        #expect(RexClient.detectAgent(from: agyProc) == .agy)

        let claudeProc = RexProcessInfo(
            foreground: .init(pid: 101, name: "claude", path: "/opt/homebrew/bin/claude", invokedPath: nil, argv0: "claude", cwd: "/tmp"),
            child: nil, ancestors: nil, home: "/Users/test"
        )
        #expect(RexClient.detectAgent(from: claudeProc) == .claude)

        let codexProc = RexProcessInfo(
            foreground: .init(pid: 102, name: "codex", path: "/usr/local/bin/codex", invokedPath: nil, argv0: "codex", cwd: "/tmp"),
            child: nil, ancestors: nil, home: "/Users/test"
        )
        #expect(RexClient.detectAgent(from: codexProc) == .codex)

        let zshProc = RexProcessInfo(
            foreground: .init(pid: 103, name: "zsh", path: "/bin/zsh", invokedPath: "/bin/zsh", argv0: "-zsh", cwd: "/tmp"),
            child: nil, ancestors: nil, home: "/Users/test"
        )
        #expect(RexClient.detectAgent(from: zshProc) == nil)
    }

    @Test("Workspace rsync guard refuses home and root directories")
    func workspaceSyncGuard() {
        #expect(HandoffEngine.isSafeWorkspaceToSync(path: "/Users/kikocoelho", homePath: "/Users/kikocoelho") == false)
        #expect(HandoffEngine.isSafeWorkspaceToSync(path: "/Users/kikocoelho/", homePath: "/Users/kikocoelho") == false)
        #expect(HandoffEngine.isSafeWorkspaceToSync(path: "/", homePath: "/Users/kikocoelho") == false)
        #expect(HandoffEngine.isSafeWorkspaceToSync(path: "/Users/kikocoelho/conductor/repos/Corona", homePath: "/Users/kikocoelho") == true)
    }

    @Test("Mid-turn heuristic catches active Claude/Codex indicators")
    func midTurnHeuristic() {
        #expect(RexClient.looksMidTurn("Read checkout.ts\n✻ Working on step 3 of 8…\nesc to interrupt") == true)
        #expect(RexClient.looksMidTurn("Done! All tests pass.\n❯ ") == false)
    }

    @Test("Rsync outbound arguments always protect .env and respect .gitignore")
    func rsyncExcludesSecrets() {
        let args = GitSync.buildOutboundRsyncArgs(
            localDir: "/Users/kikocoelho/project",
            sshHost: "boxd-rex.nyc.boxd",
            remoteDir: "/Users/kikocoelho/project",
            extraExcludes: ["node_modules"]
        )
        #expect(args.contains("--filter=:- .gitignore"))
        #expect(args.contains("--exclude=.env"))
        #expect(args.contains("--exclude=.env.*"))
        #expect(args.contains("--exclude=.git/index.lock"))
        #expect(args.contains("--exclude=node_modules"))
        #expect(args[args.count - 2] == "/Users/kikocoelho/project/")
        #expect(args[args.count - 1] == "boxd-rex.nyc.boxd:/Users/kikocoelho/project/")
    }

    @Test("HandoffState persists and loads round-trip")
    func handoffStatePersistence() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("corona-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let fileURL = tmpDir.appendingPathComponent("state.json")

        let anchor = GitAnchor(
            repoRoot: "/Users/kikocoelho/repo",
            branch: "main",
            headCommit: "abc1234",
            workingTreeHash: "deadbeef",
            hadDirtyFiles: false
        )
        let session = HandedOffSession(
            agent: .claude,
            localSessionId: "session:local-1",
            localBlockId: "block:local-1",
            remoteSessionId: "session:remote-1",
            remoteBlockId: "block:remote-1",
            cwd: "/Users/kikocoelho/repo",
            repoRoot: "/Users/kikocoelho/repo",
            gitAnchor: anchor,
            agentSessionId: "uuid-1234",
            transcriptPath: "/Users/kikocoelho/.claude/projects/-Users-kikocoelho-repo/uuid-1234.jsonl",
            wasMidTurn: true,
            handedOffAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let state = HandoffState(
            active: true,
            vmName: "boxd-rex",
            rexHostLabel: "boxd-rex",
            sshHost: "boxd-rex.nyc.boxd",
            handedOffAt: Date(timeIntervalSince1970: 1_700_000_000),
            sessions: [session]
        )

        try state.save(to: fileURL)
        let loaded = HandoffState.load(from: fileURL)
        #expect(loaded == state)

        HandoffState.clear(at: fileURL)
        #expect(HandoffState.load(from: fileURL) == nil)
    }

    @Test("Resume command generation matches Rex/agent CLI flags")
    func resumeCommands() {
        #expect(AgentKind.agy.resumeCommand(sessionId: "conv-1") == ["agy", "--resume", "conv-1"])
        #expect(AgentKind.agy.resumeCommand(sessionId: nil) == ["agy", "--continue"])
        #expect(AgentKind.claude.resumeCommand(sessionId: "abc") == ["claude", "--resume", "abc"])
        #expect(AgentKind.claude.resumeCommand(sessionId: nil) == ["claude", "--continue"])
        #expect(AgentKind.codex.resumeCommand(sessionId: "xyz") == ["codex", "resume", "xyz"])
        #expect(AgentKind.gemini.resumeCommand(sessionId: "g1") == ["gemini", "--resume", "g1"])
    }

    @Test("Busy-only filter skips idle panes while preserving busy panes")
    func busyOnlyFiltering() {
        let idle = DiscoveredAgentPane(
            agent: .agy, sessionId: "s1", sessionLabel: "sunlit-valley",
            blockId: "b1", pid: 1, cwd: "/Users/test", agentSessionId: nil, transcriptPath: nil, isMidTurn: false
        )
        let busy = DiscoveredAgentPane(
            agent: .claude, sessionId: "s2", sessionLabel: "feature",
            blockId: "b2", pid: 2, cwd: "/Users/test/app", agentSessionId: "u1", transcriptPath: nil, isMidTurn: true
        )
        #expect(HandoffEngine.filterDiscoveries([idle, busy], onlyBusy: false).count == 2)
        let filtered = HandoffEngine.filterDiscoveries([idle, busy], onlyBusy: true)
        #expect(filtered.count == 1)
        #expect(filtered.first?.blockId == "b2")
    }

    @Test("Config decodes legacy JSON missing onlyHandOffBusyAgents with safe default")
    func legacyConfigDecoding() throws {
        let json = #"{"vmName":"boxd-rex","rexHostLabel":"boxd-rex","sshHost":"boxd-rex.nyc.boxd"}"#
        let cfg = try JSONDecoder().decode(CoronaConfig.self, from: Data(json.utf8))
        #expect(cfg.vmName == "boxd-rex")
        #expect(cfg.onlyHandOffBusyAgents == true)
    }
}
