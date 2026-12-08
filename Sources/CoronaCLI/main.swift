import CoronaCore
import Foundation

@main
struct CoronaCLI {
    static let version = "0.1.0"

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let command = args.first ?? "help"
        let rest = Array(args.dropFirst())

        do {
            switch command {
            case "status":
                try await runStatus(args: rest)
            case "doctor":
                await runDoctor(args: rest)
            case "up", "handover":
                try await runUp(args: rest)
            case "down", "pullback":
                try await runDown(args: rest)
            case "angle":
                await runAngle(args: rest)
            case "config":
                try runConfig(args: rest)
            case "version", "--version", "-V":
                print("corona \(version)")
            case "help", "--help", "-h":
                printUsage()
            default:
                fputs("Unknown command: \(command)\n\n", stderr)
                printUsage()
                exit(1)
            }
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        corona \(version) — Close the lid. Keep coding on Rex + Boxd.

        Usage:
          corona status [--json]            Show lid angle, boxd VM state, local Rex agents & handoff state
          corona doctor [--fix]             Verify lid sensor, Rex, Boxd, remote host & path symlink
          corona up [--dry-run] [--session NAME] [--only-busy]  Hand off active local Rex agents to boxd-rex
          corona down [options]             Pull work back to local Rex and hibernate boxd-rex
            --dry-run                       Preview without touching remote VM or git
            --keep-awake                    Don't hibernate/pause boxd-rex after pulling back
            --no-apply                      Keep cloud changes on lid-handoff/* branch without applying
          corona angle [--watch]            Read the MacBook lid angle sensor (degrees)
          corona config [show|init|set K V] View or edit ~/.config/corona/config.json
          corona version                    Print version
        """)
    }

    static func runStatus(args: [String]) async throws {
        let asJSON = args.contains("--json")
        let sensor = LidAngleSensor()
        defer { sensor.close() }
        let engine = HandoffEngine(config: .load())
        let snap = await engine.status(sensor: sensor)

        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snap)
            print(String(data: data, encoding: .utf8) ?? "{}")
            return
        }

        let angleStr = snap.lidAngle.map { String(format: "%.0f°", $0) } ?? "unavailable"
        print("Corona Status")
        print("  Lid angle:        \(angleStr)\(snap.hasExternalDisplay ? " (external display connected)" : "")")
        print("  Boxd VM:          \(snap.vmName) [\(snap.vmStatus)]\(snap.vmSize.map { " · \($0)" } ?? "")")
        if let active = snap.activeHandoff, active.active {
            print("  Active handoff:   YES (\(active.sessions.count) session(s) on \(active.vmName))")
            for s in active.sessions {
                print("    • \(s.agent.displayName)  \(s.cwd)  (remote: \(s.remoteSessionId))")
            }
        } else {
            print("  Active handoff:   none (working locally)")
        }
        print("  Local Rex agents: \(snap.localAgents.count)")
        for a in snap.localAgents {
            let state = a.isMidTurn ? "busy" : "idle"
            let sid = a.agentSessionId ?? "unknown-id"
            print("    • [\(a.sessionLabel)] \(a.agent.displayName) (\(state)) — \(a.cwd) [\(sid)]")
        }
    }

    static func runDoctor(args: [String]) async {
        let fix = args.contains("--fix")
        let engine = HandoffEngine(config: .load())
        let checks = await engine.doctor(fix: fix)

        var allOk = true
        for check in checks {
            let icon = check.ok ? "✓" : "✗"
            print("\(icon) \(check.name): \(check.detail)")
            if let hint = check.fixHint {
                print("    fix: \(hint)")
            }
            if !check.ok { allOk = false }
        }
        if !allOk {
            exit(1)
        }
    }

    static func runUp(args: [String]) async throws {
        let dryRun = args.contains("--dry-run")
        let onlyBusy = args.contains("--only-busy")
        var sessionFilter: String?
        if let idx = args.firstIndex(of: "--session"), idx + 1 < args.count {
            sessionFilter = args[idx + 1]
        }
        let engine = HandoffEngine(config: .load())
        let result = try await engine.handOver(dryRun: dryRun, sessionFilter: sessionFilter, onlyBusy: onlyBusy) { progress in
            print(String(format: "[%4.1fs] %-12s %@", progress.elapsedSeconds, (progress.step as NSString).utf8String!, progress.detail))
        }

        if let reason = result.skippedReason {
            print("Skipped: \(reason)")
            return
        }
        if dryRun {
            print("Dry run complete — would hand over \(result.handedOffSessions.count) session(s):")
            for s in result.handedOffSessions {
                print("  • \(s.agent.displayName) in \(s.cwd) (session: \(s.agentSessionId ?? "auto"))")
            }
            return
        }
        print(String(format: "Handed off %d session(s) in %.1fs.", result.handedOffSessions.count, result.elapsedSeconds))
    }

    static func runDown(args: [String]) async throws {
        let dryRun = args.contains("--dry-run")
        let keepAwake = args.contains("--keep-awake")
        let noApply = args.contains("--no-apply")
        let engine = HandoffEngine(config: .load())

        let result = try await engine.pullBack(dryRun: dryRun, keepAwake: keepAwake, noApply: noApply) { progress in
            print(String(format: "[%4.1fs] %-12s %@", progress.elapsedSeconds, (progress.step as NSString).utf8String!, progress.detail))
        }

        if result.outcomes.isEmpty {
            print("No active handoff to pull back.")
            return
        }

        for (session, outcome) in result.outcomes {
            let summary: String
            switch outcome {
            case .noRemoteChanges:
                summary = "no git changes"
            case let .appliedCleanly(branch):
                summary = "applied cleanly (\(branch))"
            case let .keptOnBranch(branch, reason):
                summary = "kept on branch \(branch) — \(reason)"
            case .nonGitSynced:
                summary = "non-git workspace"
            }
            print("  • \(session.agent.displayName) (\(session.cwd)): \(summary)")
        }
        print(String(format: "Pulled back in %.1fs. VM status: %@.", result.elapsedSeconds, result.vmFinalStatus))
    }

    static func runAngle(args: [String]) async {
        let watch = args.contains("--watch")
        let sensor = LidAngleSensor()
        defer { sensor.close() }

        guard sensor.open() else {
            fputs("Lid angle sensor not available on this Mac.\n", stderr)
            exit(1)
        }

        if !watch {
            if let angle = sensor.readAngle() {
                print(String(format: "%.1f°", angle))
            } else {
                fputs("Failed to read lid angle.\n", stderr)
                exit(1)
            }
            return
        }

        print("Watching lid angle (Ctrl+C to stop)...")
        while true {
            if let angle = sensor.readAngle() {
                let ext = DisplayDetector.hasExternalDisplay() ? " [external display]" : ""
                print(String(format: "\rLid angle: %5.1f°%@   ", angle, ext), terminator: "")
                fflush(stdout)
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    static func runConfig(args: [String]) throws {
        let sub = args.first ?? "show"
        var config = CoronaConfig.load()

        switch sub {
        case "init":
            try config.save()
            print("Wrote config to \(CoronaConfig.configURL.path)")
        case "show":
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            print("# \(CoronaConfig.configURL.path)")
            print(String(data: data, encoding: .utf8) ?? "{}")
        case "set":
            guard args.count >= 3 else {
                fputs("Usage: corona config set <key> <value>\n", stderr)
                exit(1)
            }
            let key = args[1]
            let val = args[2]
            switch key {
            case "vmName": config.vmName = val
            case "rexHostLabel": config.rexHostLabel = val
            case "sshHost": config.sshHost = val
            case "closeAngleThreshold":
                guard let n = Double(val) else { throw NSError(domain: "Corona", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid number: \(val)"]) }
                config.closeAngleThreshold = n
            case "openAngleThreshold":
                guard let n = Double(val) else { throw NSError(domain: "Corona", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid number: \(val)"]) }
                config.openAngleThreshold = n
            case "sleepMode":
                guard let mode = CloudSleepMode(rawValue: val) else {
                    throw NSError(domain: "Corona", code: 1, userInfo: [NSLocalizedDescriptionKey: "sleepMode must be 'hibernate' or 'pause'"])
                }
                config.sleepMode = mode
            case "ignoreWithExternalDisplay":
                config.ignoreWithExternalDisplay = (val == "true" || val == "1")
            case "onlyHandOffBusyAgents":
                config.onlyHandOffBusyAgents = (val == "true" || val == "1")
            case "autoApplyWhenClean":
                config.autoApplyWhenClean = (val == "true" || val == "1")
            default:
                fputs("Unknown config key: \(key)\n", stderr)
                exit(1)
            }
            try config.save()
            print("Updated \(key) = \(val)")
        default:
            fputs("Unknown config subcommand: \(sub)\n", stderr)
            exit(1)
        }
    }
}
