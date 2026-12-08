import AppKit
import CoronaCore
import SwiftUI

@main
struct CoronaApp: App {
    @State private var controller = CoronaController()

    var body: some Scene {
        MenuBarExtra {
            CoronaPopoverView(controller: controller)
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: CoronaIcons.menuBarCrown(dimmed: !controller.autoHandoffEnabled && controller.phase == .local))
                if controller.phase == .inCloud {
                    Text("Cloud")
                } else if controller.phase == .handingOver {
                    Text("↑")
                } else if controller.phase == .pullingBack {
                    Text("↓")
                } else if let angle = controller.lidAngle, angle < 65 {
                    Text("\(Int(angle))°")
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

private enum PopoverRoute: Equatable {
    case main
    case settings
}

struct CoronaPopoverView: View {
    @Bindable var controller: CoronaController
    @State private var route: PopoverRoute = .main
    @State private var confirmingQuit = false
    @State private var reloadedFlash = false

    private let brandImage = CoronaIcons.brandMark(points: 28)

    var body: some View {
        VStack(spacing: 0) {
            if route == .main {
                mainView
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            } else {
                settingsView
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .frame(width: 312)
        .animation(.easeOut(duration: 0.16), value: route)
        .animation(.easeOut(duration: 0.15), value: confirmingQuit)
    }

    // MARK: - Main View (Clean, focused on status & handoff)

    private var mainView: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 10) {
                Image(nsImage: brandImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Corona")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("Rex + Boxd")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()
                statusPill
            }

            // Lid angle + Boxd VM telemetry
            VStack(alignment: .leading, spacing: 10) {
                if let angle = controller.lidAngle {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Label("Lid angle", systemImage: "angle")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(angle.rounded()))°")
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(angle < controller.config.closeAngleThreshold ? .orange : .primary)
                        }

                        LidAngleGauge(
                            angle: angle,
                            threshold: controller.config.closeAngleThreshold
                        )

                        HStack {
                            if !controller.autoHandoffEnabled {
                                Text("Auto hand-off paused")
                                    .foregroundStyle(.orange)
                            } else if controller.hasExternalDisplay && controller.config.ignoreWithExternalDisplay {
                                Text("Paused · external display connected")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Hands over below \(Int(controller.config.closeAngleThreshold))°")
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                        }
                        .font(.system(size: 10.5))
                    }
                }

                Divider().opacity(0.45)

                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "cloud")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(controller.config.vmName)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        if !controller.vmSize.isEmpty {
                            Text(controller.vmSize)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(vmStatusColor)
                            .frame(width: 6, height: 6)
                        Text(controller.vmStatus)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(controller.vmStatus == "running" ? .primary : .secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .padding(11)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
            )

            // Active sessions
            sessionsSection

            // Error callout (only if present)
            if let err = controller.lastError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Primary action
            actionsSection

            Divider().opacity(0.5)

            // Clean icon-only footer (or inline Quit confirmation)
            footerBar
        }
        .padding(14)
    }

    // MARK: - Settings / Config View

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Back header
            HStack {
                Button {
                    route = .main
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Back")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
                Text("Settings")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()

                // Optical balance spacer matching Back button width
                Color.clear.frame(width: 48, height: 1)
            }

            // Toggles group (properly right-aligned native switches)
            VStack(spacing: 10) {
                SettingToggleRow(
                    title: "Auto hand-off on lid close",
                    subtitle: "Triggers below \(Int(controller.config.closeAngleThreshold))° when undocked",
                    isOn: $controller.autoHandoffEnabled
                )

                Divider().opacity(0.45)

                SettingToggleRow(
                    title: "Only busy agents on lid close",
                    subtitle: "Skip idle prompts so VM stays asleep",
                    isOn: Binding(
                        get: { controller.onlyHandOffBusyAgents },
                        set: { controller.setOnlyHandOffBusyAgents($0) }
                    )
                )

                Divider().opacity(0.45)

                SettingToggleRow(
                    title: "Launch at login",
                    subtitle: "Start on boot and stay in menu bar",
                    isOn: Binding(
                        get: { controller.launchAtLoginEnabled },
                        set: { controller.setLaunchAtLogin($0) }
                    )
                )
            }
            .padding(11)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
            )

            // Config file controls
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Configuration")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Sleep: \(controller.config.sleepMode.rawValue)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 8) {
                    Button {
                        controller.openConfigFile()
                    } label: {
                        Label("Open config.json", systemImage: "doc.text")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        controller.reloadConfig()
                        reloadedFlash = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.4))
                            reloadedFlash = false
                        }
                    } label: {
                        Label(reloadedFlash ? "Reloaded" : "Reload", systemImage: reloadedFlash ? "checkmark" : "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            // Recent Activity log
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Recent Activity")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !controller.timeline.isEmpty {
                        Text("\(controller.timeline.count)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }

                if controller.timeline.isEmpty {
                    Text("No recent handoff activity yet.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(controller.timeline.prefix(12)) { entry in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(entry.step)
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 72, alignment: .leading)
                                        .lineLimit(1)
                                    Text(entry.detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.primary.opacity(0.88))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .padding(9)
                    }
                    .frame(maxHeight: 132)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.75)
                    )
                }
            }
        }
        .padding(14)
    }

    // MARK: - Subviews

    private var statusPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(phaseColor)
                .frame(width: 7, height: 7)
            Text(controller.phase.rawValue)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(phaseColor.opacity(0.14), in: Capsule())
    }

    private var phaseColor: Color {
        switch controller.phase {
        case .local: return .green
        case .handingOver, .pullingBack: return .orange
        case .inCloud: return .blue
        case .error: return .red
        }
    }

    private var vmStatusColor: Color {
        switch controller.vmStatus {
        case "running": return .blue
        case "standby": return .orange
        case "hibernated": return .secondary.opacity(0.6)
        default: return .red.opacity(0.8)
        }
    }

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let handoff = controller.activeHandoff, handoff.active {
                HStack {
                    Text("Running in Cloud")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(handoff.sessions.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                ForEach(handoff.sessions) { session in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 6, height: 6)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.agent.displayName)
                                .font(.system(size: 12.5, weight: .medium))
                            Text(URL(fileURLWithPath: session.cwd).lastPathComponent)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(handoff.vmName)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.blue)
                    }
                    .padding(.vertical, 2)
                }
            } else {
                HStack {
                    Text("Local Rex Agents")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(controller.localAgents.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                if controller.localAgents.isEmpty {
                    Text("No active agent panes in local Rex.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 2)
                } else {
                    ForEach(controller.localAgents, id: \.blockId) { agent in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(agent.isMidTurn ? Color.orange : Color.green)
                                .frame(width: 6, height: 6)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(agent.agent.displayName) · \(agent.sessionLabel)")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(URL(fileURLWithPath: agent.cwd).lastPathComponent)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(agent.isMidTurn ? "busy" : "idle")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(agent.isMidTurn ? .orange : .secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    private var actionsSection: some View {
        let busy = (controller.phase == .handingOver || controller.phase == .pullingBack)
        return HStack(spacing: 8) {
            if controller.phase == .inCloud {
                Button {
                    Task { await controller.performPullBack() }
                } label: {
                    Label("Pull back now", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
            } else {
                Button {
                    Task { await controller.performHandOver() }
                } label: {
                    Label(busy ? controller.phase.rawValue : "Hand over now", systemImage: "arrow.up.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
            }

            Button {
                Task { await controller.refreshStatus() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 22, height: 18)
            }
            .buttonStyle(.bordered)
            .help("Refresh status")
        }
    }

    @ViewBuilder
    private var footerBar: some View {
        if confirmingQuit {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "power")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.red)
                    Text("Close Corona?")
                        .font(.system(size: 12, weight: .semibold))
                }
                Text("Lid-close handoff will stop watching until Corona is opened again.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button("Cancel") {
                        confirmingQuit = false
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)

                    Button("Close App", role: .destructive) {
                        NSApplication.shared.terminate(nil)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.22), lineWidth: 0.75)
            )
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        } else {
            HStack {
                FooterIconButton(systemName: "gearshape", helpText: "Settings & Activity") {
                    confirmingQuit = false
                    route = .settings
                }

                Spacer()

                FooterIconButton(systemName: "power", helpText: "Quit Corona", isDestructive: true) {
                    confirmingQuit = true
                }
            }
            .transition(.opacity)
        }
    }
}

// MARK: - Supporting Components

private struct LidAngleGauge: View {
    let angle: Double
    let threshold: Double
    private let maxAngle: Double = 135.0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let progress = CGFloat(min(max(angle / maxAngle, 0), 1))
            let thresholdX = CGFloat(min(max(threshold / maxAngle, 0), 1)) * w
            let isBelow = angle < threshold

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.11))
                    .frame(height: 5)

                Capsule()
                    .fill(isBelow ? Color.orange : Color.accentColor)
                    .frame(width: max(5, w * progress), height: 5)

                // Crisp threshold tick mark at 45°
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.primary.opacity(0.45))
                    .frame(width: 1.5, height: 9)
                    .offset(x: thresholdX - 0.75)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 10)
    }
}

private struct SettingToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

private struct FooterIconButton: View {
    let systemName: String
    let helpText: String
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(
                    hovered
                        ? (isDestructive ? Color.red : Color.primary)
                        : Color.secondary
                )
                .frame(width: 28, height: 26)
                .background(
                    hovered
                        ? (isDestructive ? Color.red.opacity(0.12) : Color.primary.opacity(0.08))
                        : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hovered = hovering
        }
        .help(helpText)
    }
}
