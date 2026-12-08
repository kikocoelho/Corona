import Foundation

/// Manages a macOS LaunchAgent (`~/Library/LaunchAgents/dev.kikocoelho.corona.plist`)
/// so Corona starts automatically when the Mac boots/logs in and stays running in the menu bar.
public enum LaunchAtLogin {
    public static let label = "dev.kikocoelho.corona"

    public static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    public static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    private static var executablePath: String {
        let installed = "/Applications/Corona.app/Contents/MacOS/CoronaApp"
        if FileManager.default.isExecutableFile(atPath: installed) {
            return installed
        }
        return Bundle.main.executablePath ?? CommandLine.arguments[0]
    }

    public static func enable() throws {
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": [
                "SuccessfulExit": false,
            ],
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]

        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)

        // Register with launchd for future logins (ignore if already bootstrapped).
        let uid = getuid()
        _ = runLaunchctl(["bootstrap", "gui/\(uid)", plistURL.path])
    }

    public static func disable() throws {
        let uid = getuid()
        _ = runLaunchctl(["bootout", "gui/\(uid)/\(label)"])
        if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    /// On first launch from `/Applications/Corona.app`, enable Launch at Login automatically
    /// so Corona stays in the menu bar across reboots. Respects user choice afterward.
    public static func enableOnFirstInstallIfNeeded() {
        let defaultsKey = "corona.didAutoEnableLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: defaultsKey) else { return }
        let runningFromApplications = (Bundle.main.bundlePath == "/Applications/Corona.app")
        guard runningFromApplications else { return }
        try? enable()
        UserDefaults.standard.set(true, forKey: defaultsKey)
    }

    @discardableResult
    private static func runLaunchctl(_ args: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }
}
