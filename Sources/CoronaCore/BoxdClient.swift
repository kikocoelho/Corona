import Foundation

public struct BoxdMachineInfo: Codable, Sendable, Equatable {
    public let name: String
    public let id: String?
    public let status: String
    public let size: String?
    public let url: String?
    public let ssh: String?
    public let autoSuspend: String?
    public let autoHibernate: String?

    enum CodingKeys: String, CodingKey {
        case name, id, status, size, url, ssh
        case autoSuspend = "auto_suspend"
        case autoHibernate = "auto_hibernate"
    }
}

public struct BoxdStateResponse: Codable, Sendable, Equatable {
    public let name: String
    public let status: String
}

public struct BoxdClient: Sendable {
    public let binary: String
    public let runner: any ProcessRunning

    public init(binary: String, runner: any ProcessRunning = SystemProcessRunner()) {
        self.binary = binary
        self.runner = runner
    }

    public func getMachine(_ name: String) async throws -> BoxdMachineInfo {
        let out = try await runner.runChecked(binary, arguments: ["machine", "get", name, "--json"], timeoutSeconds: 15)
        let data = Data(out.utf8)
        return try JSONDecoder().decode(BoxdMachineInfo.self, from: data)
    }

    @discardableResult
    public func wake(_ name: String) async throws -> BoxdStateResponse {
        let out = try await runner.runChecked(binary, arguments: ["machine", "wake", name, "--json"], timeoutSeconds: 30)
        return try JSONDecoder().decode(BoxdStateResponse.self, from: Data(out.utf8))
    }

    @discardableResult
    public func resume(_ name: String) async throws -> BoxdStateResponse {
        let out = try await runner.runChecked(binary, arguments: ["machine", "resume", name, "--json"], timeoutSeconds: 15)
        return try JSONDecoder().decode(BoxdStateResponse.self, from: Data(out.utf8))
    }

    @discardableResult
    public func start(_ name: String) async throws -> BoxdStateResponse {
        let out = try await runner.runChecked(binary, arguments: ["machine", "start", name, "--json"], timeoutSeconds: 30)
        return try JSONDecoder().decode(BoxdStateResponse.self, from: Data(out.utf8))
    }

    /// Ensures the VM is in `running` state regardless of whether it was hibernated, standby, or stopped.
    public func ensureRunning(_ name: String) async throws -> String {
        let info = try await getMachine(name)
        switch info.status {
        case "running":
            return "running"
        case "hibernated", "hibernating":
            _ = try await wake(name)
            return "woke"
        case "standby", "suspended":
            _ = try await resume(name)
            return "resumed"
        case "stopped":
            _ = try await start(name)
            return "started"
        default:
            return info.status
        }
    }

    @discardableResult
    public func sleep(_ name: String, mode: CloudSleepMode) async throws -> BoxdStateResponse {
        let verb = mode == .hibernate ? "hibernate" : "pause"
        let out = try await runner.runChecked(binary, arguments: ["machine", verb, name, "--json"], timeoutSeconds: 30)
        return try JSONDecoder().decode(BoxdStateResponse.self, from: Data(out.utf8))
    }

    public func exec(_ name: String, command: String, timeoutSeconds: Double = 30) async throws -> CommandResult {
        try await runner.run(binary, arguments: ["machine", "exec", name, "--", command], timeoutSeconds: timeoutSeconds)
    }

    /// Polls SSH until `sshHost` answers a trivial command or `timeoutSeconds` elapses.
    public func waitForSSH(sshHost: String, timeoutSeconds: Double = 20.0) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        var lastError = ""
        while Date() < deadline {
            let result = try await runner.run(
                "ssh",
                arguments: [
                    "-o", "BatchMode=yes",
                    "-o", "ConnectTimeout=3",
                    "-o", "StrictHostKeyChecking=accept-new",
                    sshHost,
                    "true",
                ],
                timeoutSeconds: 6
            )
            if result.succeeded {
                return
            }
            lastError = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            try? await Task.sleep(for: .milliseconds(350))
        }
        throw ShellError.timedOut(
            command: "ssh \(sshHost) readiness (\(lastError))",
            timeoutSeconds: timeoutSeconds
        )
    }
}
