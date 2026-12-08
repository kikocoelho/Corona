import AppKit
import Foundation
import IOKit
import IOKit.pwr_mgt

/// Hooks macOS IOKit power management (`IORegisterForSystemPower`) so Corona can defer
/// clamshell/system sleep for up to ~25s (kernel ceiling is 30s) while hand-off finishes,
/// without requiring root or risking a stuck-awake Mac if the app crashes.
public final class PowerSleepGate: @unchecked Sendable {
    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var wakeObserver: NSObjectProtocol?
    private let maxHoldSeconds: Double

    /// Called when macOS is about to sleep. Sleep stays deferred until the closure finishes
    /// (or `maxHoldSeconds` elapses).
    public var onSystemWillSleep: (@Sendable () async -> Void)?
    /// Called after macOS wakes from sleep.
    public var onSystemDidWake: (@Sendable () async -> Void)?

    public init(maxHoldSeconds: Double = 25.0) {
        self.maxHoldSeconds = min(max(maxHoldSeconds, 2.0), 28.0)
    }

    deinit {
        stop()
    }

    public func start() {
        guard rootPort == 0 else { return }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        var portRef: IONotificationPortRef?
        var notifierObj: io_object_t = 0

        let port = IORegisterForSystemPower(
            selfPtr,
            &portRef,
            { refcon, _, messageType, messageArgument in
                guard let refcon else { return }
                let gate = Unmanaged<PowerSleepGate>.fromOpaque(refcon).takeUnretainedValue()
                gate.handlePowerMessage(messageType: messageType, messageArgument: messageArgument)
            },
            &notifierObj
        )

        guard port != 0, let portRef else { return }
        self.rootPort = port
        self.notifyPort = portRef
        self.notifier = notifierObj

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            IONotificationPortGetRunLoopSource(portRef).takeUnretainedValue(),
            .commonModes
        )

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, let cb = self.onSystemDidWake else { return }
            Task { await cb() }
        }
    }

    public func stop() {
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
        if notifier != 0 {
            IODeregisterForSystemPower(&notifier)
            notifier = 0
        }
        if let portRef = notifyPort {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                IONotificationPortGetRunLoopSource(portRef).takeUnretainedValue(),
                .commonModes
            )
            IONotificationPortDestroy(portRef)
            notifyPort = nil
        }
        if rootPort != 0 {
            IOServiceClose(rootPort)
            rootPort = 0
        }
    }

    private func handlePowerMessage(messageType: UInt32, messageArgument: UnsafeMutableRawPointer?) {
        let token = Int(bitPattern: messageArgument)
        let kCanSleep: UInt32 = 0xe0000270
        let kWillSleep: UInt32 = 0xe0000280

        switch messageType {
        case kCanSleep:
            // Allow idle sleep queries immediately; real handoff gating runs on WillSleep.
            IOAllowPowerChange(rootPort, token)

        case kWillSleep:
            guard let handler = onSystemWillSleep else {
                IOAllowPowerChange(rootPort, token)
                return
            }
            let port = rootPort
            let holdCap = maxHoldSeconds
            let once = OnceFlag()

            Task.detached(priority: .userInitiated) {
                await withTaskGroup(of: Void.self) { group in
                    group.addTask {
                        await handler()
                    }
                    group.addTask {
                        try? await Task.sleep(for: .seconds(holdCap))
                    }
                    _ = await group.next()
                    group.cancelAll()
                }
                if once.tryClaim() {
                    IOAllowPowerChange(port, token)
                }
            }

        default:
            break
        }
    }
}
