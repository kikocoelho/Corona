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

struct CoronaPopoverView: View {
    @Bindable var controller: CoronaController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            Divider()
            telemetrySection
            Divider()
            sessionsSection
            actionsSection
            if let err = controller.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
            if !controller.timeline.isEmpty {
                Divider()
                timelineSection
            }
            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 340)
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            if let appIcon = NSApplication.shared.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Corona")
                    .font(.headline)
                Text("Rex + Boxd Lid Handoff")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            statusPill
        }
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(phaseColor)
                .frame(width: 8, height: 8)
            Text(controller.phase.rawValue)
                .font(.caption.weight(.semibold))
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

    private var telemetrySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Lid angle", systemImage: "angle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                if let angle = controller.lidAngle {
                    Text(String(format: "%.0f°", angle))
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .foregroundStyle(angle < controller.config.closeAngleThreshold ? .orange : .primary)
                } else {
                    Text("No sensor")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let angle = controller.lidAngle {
                ProgressView(value: min(max(angle, 0), 135), total: 135)
                    .tint(angle < controller.config.closeAngleThreshold ? .orange : .accentColor)
                Text("Hands over below \(Int(controller.config.closeAngleThreshold))°\(controller.hasExternalDisplay && controller.config.ignoreWithExternalDisplay ? " · paused (external display)" : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Label(controller.config.vmName, systemImage: "cloud")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(controller.vmStatus)
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                    .foregroundStyle(controller.vmStatus == "running" ? .blue : .secondary)
                if !controller.vmSize.isEmpty {
                    Text("· \(controller.vmSize)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Toggle("Auto hand-off on lid close", isOn: $controller.autoHandoffEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.subheadline)

            Toggle(
                "Launch at login (keep in menu bar)",
                isOn: Binding(
                    get: { controller.launchAtLoginEnabled },
                    set: { controller.setLaunchAtLogin($0) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.subheadline)
        }
    }

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let handoff = controller.activeHandoff, handoff.active {
                Text("Running on \(handoff.vmName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(handoff.sessions) { session in
                    HStack {
                        Image(systemName: "terminal.fill")
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.agent.displayName)
                                .font(.subheadline.weight(.medium))
                            Text(URL(fileURLWithPath: session.cwd).lastPathComponent)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } else {
                Text("Local Rex Agents (\(controller.localAgents.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if controller.localAgents.isEmpty {
                    Text("No active Antigravity, Claude, Codex, or Gemini panes in Rex.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(controller.localAgents, id: \.blockId) { agent in
                        HStack {
                            Circle()
                                .fill(agent.isMidTurn ? Color.orange : Color.green)
                                .frame(width: 6, height: 6)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(agent.agent.displayName) · \(agent.sessionLabel)")
                                    .font(.subheadline.weight(.medium))
                                Text(URL(fileURLWithPath: agent.cwd).lastPathComponent)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(agent.isMidTurn ? "busy" : "idle")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var actionsSection: some View {
        HStack(spacing: 8) {
            if controller.phase == .inCloud {
                Button {
                    Task { await controller.performPullBack() }
                } label: {
                    Label("Pull back now", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            } else {
                Button {
                    Task { await controller.performHandOver() }
                } label: {
                    Label("Hand over now", systemImage: "arrow.up.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.phase == .handingOver || controller.phase == .pullingBack)
                .controlSize(.regular)
            }

            Button {
                Task { await controller.refreshStatus() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("Refresh status")
        }
    }

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recent Activity")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(controller.timeline.prefix(4)) { entry in
                HStack(alignment: .top, spacing: 6) {
                    Text(entry.step)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 74, alignment: .leading)
                    Text(entry.detail)
                        .font(.caption2)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
            }
        }
    }

    private var footerSection: some View {
        HStack {
            Button("Config…") {
                controller.openConfigFile()
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)

            Button("Reload") {
                controller.reloadConfig()
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)

            Spacer()

            Button("Quit Corona") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
