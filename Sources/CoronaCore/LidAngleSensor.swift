import CoreGraphics
import Foundation
import IOKit.hid

/// Reads the native Apple Silicon / Intel MacBook lid angle sensor via IOHIDManager.
/// Verified on Mac16,7 (M4 Pro): Product="las", VendorID=0x05AC (1452), ProductID=0x8104 (33028),
/// PrimaryUsagePage=0x0020 (32 / kHIDPage_Sensor), PrimaryUsage=0x008A (138 / Orientation).
public final class LidAngleSensor: @unchecked Sendable {
    private let lock = NSLock()
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?

    public static let vendorID = 0x05AC
    public static let productID = 0x8104
    public static let usagePage = 0x0020
    public static let usage = 0x008A

    public init() {}

    deinit {
        close()
    }

    /// Opens the HID manager and finds the lid angle sensor device.
    /// Returns true if a working sensor was found on this Mac.
    @discardableResult
    public func open() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if device != nil { return true }

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDDeviceUsagePageKey as String: Self.usagePage,
            kIOHIDDeviceUsageKey as String: Self.usage,
        ]
        IOHIDManagerSetDeviceMatching(mgr, matching as CFDictionary)

        let openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            return false
        }

        guard let devices = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>, !devices.isEmpty else {
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            return false
        }

        for candidate in devices {
            if IOHIDDeviceOpen(candidate, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
                if Self.readAngleUnlocked(from: candidate) != nil {
                    self.manager = mgr
                    self.device = candidate
                    return true
                }
                IOHIDDeviceClose(candidate, IOOptionBits(kIOHIDOptionsTypeNone))
            }
        }

        IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        return false
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if let dev = device {
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            device = nil
        }
        if let mgr = manager {
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
    }

    public var isAvailable: Bool {
        lock.lock()
        let alreadyOpen = device != nil
        lock.unlock()
        return alreadyOpen || open()
    }

    /// Reads the current lid angle in degrees (typically 0°–140°).
    /// Returns nil if this Mac has no lid angle sensor or the read failed.
    public func readAngle() -> Double? {
        lock.lock()
        defer { lock.unlock() }
        if device == nil {
            lock.unlock()
            let opened = open()
            lock.lock()
            guard opened else { return nil }
        }
        guard let dev = device else { return nil }
        return Self.readAngleUnlocked(from: dev)
    }

    private static func readAngleUnlocked(from device: IOHIDDevice) -> Double? {
        var report = [UInt8](repeating: 0, count: 8)
        var reportLength = CFIndex(report.count)
        let status = IOHIDDeviceGetReport(
            device,
            kIOHIDReportTypeFeature,
            CFIndex(1),
            &report,
            &reportLength
        )
        guard status == kIOReturnSuccess, reportLength >= 3 else {
            return nil
        }
        let raw = UInt16(report[1]) | (UInt16(report[2]) << 8)
        let angle = Double(raw)
        guard angle >= 0 && angle <= 360 else { return nil }
        return angle
    }
}

public enum DisplayDetector {
    /// Returns true if more than one display (or a non-built-in display) is currently online.
    public static func hasExternalDisplay() -> Bool {
        var displayCount: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return false
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetOnlineDisplayList(displayCount, &displays, &displayCount) == .success else {
            return false
        }
        for id in displays.prefix(Int(displayCount)) {
            if CGDisplayIsBuiltin(id) == 0 {
                return true
            }
        }
        return false
    }
}

/// Pure, testable hysteresis + debounce state machine for lid-triggered handoff.
public struct LidTriggerStateMachine: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case none
        case triggerHandOver
        case triggerPullBack
    }

    public var closeThreshold: Double
    public var openThreshold: Double
    public var debounceSeconds: TimeInterval
    public var ignoreWithExternalDisplay: Bool

    public private(set) var isHandedOff: Bool
    private var belowThresholdSince: Date?

    public init(
        closeThreshold: Double = 45.0,
        openThreshold: Double = 60.0,
        debounceSeconds: TimeInterval = 0.3,
        ignoreWithExternalDisplay: Bool = true,
        isHandedOff: Bool = false
    ) {
        self.closeThreshold = closeThreshold
        self.openThreshold = openThreshold
        self.debounceSeconds = debounceSeconds
        self.ignoreWithExternalDisplay = ignoreWithExternalDisplay
        self.isHandedOff = isHandedOff
    }

    public mutating func setHandedOff(_ value: Bool) {
        self.isHandedOff = value
        self.belowThresholdSince = nil
    }

    public mutating func update(
        angle: Double,
        now: Date = Date(),
        hasExternalDisplay: Bool = false,
        autoHandoffEnabled: Bool = true
    ) -> Action {
        guard autoHandoffEnabled else {
            belowThresholdSince = nil
            return .none
        }

        if !isHandedOff {
            if ignoreWithExternalDisplay && hasExternalDisplay {
                belowThresholdSince = nil
                return .none
            }
            if angle < closeThreshold {
                if let since = belowThresholdSince {
                    if now.timeIntervalSince(since) >= debounceSeconds {
                        belowThresholdSince = nil
                        isHandedOff = true
                        return .triggerHandOver
                    }
                } else {
                    belowThresholdSince = now
                    if debounceSeconds <= 0 {
                        belowThresholdSince = nil
                        isHandedOff = true
                        return .triggerHandOver
                    }
                }
            } else {
                belowThresholdSince = nil
            }
            return .none
        } else {
            belowThresholdSince = nil
            if angle > openThreshold {
                isHandedOff = false
                return .triggerPullBack
            }
            return .none
        }
    }
}
