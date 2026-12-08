import AppKit
import CoronaCore
import Foundation
import Observation

public enum CoronaAppPhase: String, Sendable {
    case local = "Local"
    case handingOver = "Handing over…"
    case inCloud = "Running in cloud"
    case pullingBack = "Bringing back…"
    case error = "Attention needed"
}

public struct TimelineEntry: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let step: String
    public let detail: String
}

@MainActor
@Observable
public final class CoronaController {
    public var config: CoronaConfig
    public var phase: CoronaAppPhase = .local
    public var lidAngle: Double?
    public var sensorAvailable: Bool = false
    public var hasExternalDisplay: Bool = false
    public var autoHandoffEnabled: Bool = true
    public var onlyHandOffBusyAgents: Bool = true
    public var launchAtLoginEnabled: Bool = false
    public var vmStatus: String = "checking…"
    public var vmSize: String = ""
    public var localAgents: [CoronaStatusSnapshot.LocalAgentSummary] = []
    public var activeHandoff: HandoffState?
    public var timeline: [TimelineEntry] = []
    public var lastError: String?

    private let sensor = LidAngleSensor()
    private var sleepGate: PowerSleepGate?
    private var triggerMachine: LidTriggerStateMachine
    private var pollTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var isTransitioning = false

    public init() {
        let cfg = CoronaConfig.load()
        self.config = cfg
        let existing = HandoffState.load()
        self.activeHandoff = existing
        let alreadyInCloud = existing?.active == true
        self.phase = alreadyInCloud ? .inCloud : .local
        self.triggerMachine = LidTriggerStateMachine(
            closeThreshold: cfg.closeAngleThreshold,
            openThreshold: cfg.openAngleThreshold,
            debounceSeconds: Double(cfg.debounceMs) / 1000.0,
            ignoreWithExternalDisplay: cfg.ignoreWithExternalDisplay,
            isHandedOff: alreadyInCloud
        )
        NSApplication.shared.setActivationPolicy(.accessory)
        LaunchAtLogin.enableOnFirstInstallIfNeeded()
        self.onlyHandOffBusyAgents = cfg.onlyHandOffBusyAgents
        self.launchAtLoginEnabled = LaunchAtLogin.isEnabled
        start()
    }

    public func setOnlyHandOffBusyAgents(_ enabled: Bool) {
        onlyHandOffBusyAgents = enabled
        config.onlyHandOffBusyAgents = enabled
        try? config.save()
        appendTimeline(step: "Config", detail: enabled ? "Auto hand-off restricted to busy agents" : "Auto hand-off includes idle agents")
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try LaunchAtLogin.enable()
                appendTimeline(step: "Startup", detail: "Enabled Launch at Login (stays in menu bar)")
            } else {
                try LaunchAtLogin.disable()
                appendTimeline(step: "Startup", detail: "Disabled Launch at Login")
            }
            launchAtLoginEnabled = LaunchAtLogin.isEnabled
        } catch {
            lastError = error.localizedDescription
            launchAtLoginEnabled = LaunchAtLogin.isEnabled
        }
    }

    public var menuBarSymbol: String {
        switch phase {
        case .local:
            return autoHandoffEnabled ? "laptopcomputer" : "laptopcomputer.slash"
        case .handingOver:
            return "arrow.up.circle.fill"
        case .inCloud:
            return "cloud.bolt.fill"
        case .pullingBack:
            return "arrow.down.circle.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }

    public func start() {
        sensorAvailable = sensor.open()
        if sensorAvailable {
            lidAngle = sensor.readAngle()
        }
        hasExternalDisplay = DisplayDetector.hasExternalDisplay()

        // Hook IOKit power sleep deferral + wake observer.
        let gate = PowerSleepGate(maxHoldSeconds: config.maxSleepHoldSeconds)
        gate.onSystemWillSleep = { [weak self] in
            guard let self else { return }
            await self.handleSystemWillSleep()
        }
        gate.onSystemDidWake = { [weak self] in
            guard let self else { return }
            await self.handleSystemDidWake()
        }
        gate.start()
        self.sleepGate = gate

        // High-frequency lid sensor poll (150ms).
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.pollSensorTick()
                try? await Task.sleep(for: .milliseconds(150))
            }
        }

        // Periodic status refresh (every 8s).
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshStatus()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func pollSensorTick() {
        guard sensorAvailable, let angle = sensor.readAngle() else { return }
        lidAngle = angle
        let ext = DisplayDetector.hasExternalDisplay()
        hasExternalDisplay = ext

        guard !isTransitioning else { return }

        let action = triggerMachine.update(
            angle: angle,
            now: Date(),
            hasExternalDisplay: ext,
            autoHandoffEnabled: autoHandoffEnabled
        )

        switch action {
        case .none:
            break
        case .triggerHandOver:
            appendTimeline(step: "Lid closing", detail: String(format: "Angle %.0f° < %.0f° — starting handoff", angle, config.closeAngleThreshold))
            Task { await self.performHandOver(automatic: true) }
        case .triggerPullBack:
            appendTimeline(step: "Lid opened", detail: String(format: "Angle %.0f° > %.0f° — bringing work back", angle, config.openAngleThreshold))
            Task { await self.performPullBack() }
        }
    }

    private func handleSystemWillSleep() async {
        // If lid-angle trigger already started handoff, wait for it to finish before allowing sleep.
        if isTransitioning {
            let deadline = Date().addingTimeInterval(config.maxSleepHoldSeconds - 1.0)
            while isTransitioning && Date() < deadline {
                try? await Task.sleep(for: .milliseconds(150))
            }
            return
        }

        // Fallback if lid closed faster than polling or on Macs without a lid angle sensor.
        guard autoHandoffEnabled, phase == .local else { return }
        if config.ignoreWithExternalDisplay && DisplayDetector.hasExternalDisplay() { return }

        appendTimeline(step: "System sleep", detail: "macOS entering sleep — running handoff before sleep")
        await performHandOver(automatic: true)
    }

    private func handleSystemDidWake() async {
        // Wait briefly for Wi-Fi / Tailscale / SSH to come back after wake.
        try? await Task.sleep(for: .seconds(2))
        await refreshStatus()
        guard autoHandoffEnabled, activeHandoff?.active == true, !isTransitioning else { return }
        appendTimeline(step: "Mac awake", detail: "Pulling cloud session back from \(config.vmName)")
        await performPullBack()
    }

    public func refreshStatus() async {
        let engine = HandoffEngine(config: config)
        let snap = await engine.status(sensor: nil)
        vmStatus = snap.vmStatus
        vmSize = snap.vmSize ?? ""
        localAgents = snap.localAgents
        activeHandoff = snap.activeHandoff
        if !isTransitioning {
            if snap.activeHandoff?.active == true {
                phase = .inCloud
                triggerMachine.setHandedOff(true)
            } else if phase == .inCloud {
                phase = .local
                triggerMachine.setHandedOff(false)
            }
        }
    }

    public func performHandOver(automatic: Bool = false) async {
        guard !isTransitioning else { return }
        isTransitioning = true
        lastError = nil
        phase = .handingOver
        defer { isTransitioning = false }

        let engine = HandoffEngine(config: config)
        let onlyBusy = automatic && onlyHandOffBusyAgents
        do {
            let result = try await engine.handOver(dryRun: false, onlyBusy: onlyBusy) { [weak self] progress in
                Task { @MainActor in
                    self?.appendTimeline(step: progress.step, detail: progress.detail)
                }
            }
            if let skipped = result.skippedReason {
                appendTimeline(step: "Skipped", detail: skipped)
                phase = (HandoffState.load()?.active == true) ? .inCloud : .local
                triggerMachine.setHandedOff(phase == .inCloud)
            } else {
                phase = .inCloud
                triggerMachine.setHandedOff(true)
                activeHandoff = HandoffState.load()
                vmStatus = "running"
            }
        } catch {
            lastError = error.localizedDescription
            phase = .error
            triggerMachine.setHandedOff(false)
            appendTimeline(step: "Error", detail: error.localizedDescription)
        }
    }

    public func performPullBack(keepAwake: Bool = false) async {
        guard !isTransitioning else { return }
        isTransitioning = true
        lastError = nil
        phase = .pullingBack
        defer { isTransitioning = false }

        let engine = HandoffEngine(config: config)
        do {
            let result = try await engine.pullBack(dryRun: false, keepAwake: keepAwake) { [weak self] progress in
                Task { @MainActor in
                    self?.appendTimeline(step: progress.step, detail: progress.detail)
                }
            }
            for (session, outcome) in result.outcomes {
                if case let .keptOnBranch(branch, reason) = outcome {
                    appendTimeline(step: "Branch saved", detail: "\(URL(fileURLWithPath: session.cwd).lastPathComponent): \(branch) (\(reason))")
                }
            }
            activeHandoff = nil
            vmStatus = result.vmFinalStatus
            phase = .local
            triggerMachine.setHandedOff(false)
            await refreshStatus()
        } catch {
            lastError = error.localizedDescription
            phase = .error
            appendTimeline(step: "Error", detail: error.localizedDescription)
        }
    }

    public func reloadConfig() {
        let cfg = CoronaConfig.load()
        config = cfg
        onlyHandOffBusyAgents = cfg.onlyHandOffBusyAgents
        triggerMachine.closeThreshold = cfg.closeAngleThreshold
        triggerMachine.openThreshold = cfg.openAngleThreshold
        triggerMachine.debounceSeconds = Double(cfg.debounceMs) / 1000.0
        triggerMachine.ignoreWithExternalDisplay = cfg.ignoreWithExternalDisplay
        appendTimeline(step: "Config", detail: "Reloaded ~/.config/corona/config.json")
    }

    public func openConfigFile() {
        let url = CoronaConfig.configURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? config.save()
        }
        NSWorkspace.shared.open(url)
    }

    private func appendTimeline(step: String, detail: String) {
        timeline.insert(TimelineEntry(timestamp: Date(), step: step, detail: detail), at: 0)
        if timeline.count > 20 {
            timeline.removeLast(timeline.count - 20)
        }
    }
}
