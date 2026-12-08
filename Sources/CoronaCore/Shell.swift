import Foundation

public struct CommandResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public var succeeded: Bool { exitCode == 0 }

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum ShellError: Error, LocalizedError, Sendable {
    case nonZeroExit(command: String, code: Int32, stderr: String)
    case timedOut(command: String, timeoutSeconds: Double)
    case launchFailed(command: String, message: String)

    public var errorDescription: String? {
        switch self {
        case let .nonZeroExit(cmd, code, stderr):
            let tail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Command failed (\(code)): \(cmd)\(tail.isEmpty ? "" : " — \(tail)")"
        case let .timedOut(cmd, secs):
            return "Command timed out after \(Int(secs))s: \(cmd)"
        case let .launchFailed(cmd, msg):
            return "Failed to launch \(cmd): \(msg)"
        }
    }
}

public protocol ProcessRunning: Sendable {
    func run(
        _ executable: String,
        arguments: [String],
        cwd: String?,
        environment: [String: String]?,
        timeoutSeconds: Double
    ) async throws -> CommandResult
}

public extension ProcessRunning {
    func run(
        _ executable: String,
        arguments: [String] = [],
        cwd: String? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: Double = 30.0
    ) async throws -> CommandResult {
        try await run(
            executable,
            arguments: arguments,
            cwd: cwd,
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )
    }

    func runChecked(
        _ executable: String,
        arguments: [String] = [],
        cwd: String? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: Double = 30.0
    ) async throws -> String {
        let result = try await run(
            executable,
            arguments: arguments,
            cwd: cwd,
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )
        guard result.succeeded else {
            let label = ([executable] + arguments).joined(separator: " ")
            throw ShellError.nonZeroExit(command: label, code: result.exitCode, stderr: result.stderr)
        }
        return result.stdout
    }
}

final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var tripped = false

    func tryClaim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if tripped { return false }
        tripped = true
        return true
    }
}

public struct SystemProcessRunner: ProcessRunning {
    public init() {}

    public func run(
        _ executable: String,
        arguments: [String],
        cwd: String?,
        environment: [String: String]?,
        timeoutSeconds: Double
    ) async throws -> CommandResult {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extraPaths = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
            "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS",
        ]

        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? ""
        let mergedPath = (extraPaths + existingPath.split(separator: ":").map(String.init))
            .reduce(into: [String]()) { acc, item in
                if !item.isEmpty && !acc.contains(item) { acc.append(item) }
            }
            .joined(separator: ":")
        env["PATH"] = mergedPath
        if let overrides = environment {
            for (k, v) in overrides { env[k] = v }
        }

        let resolvedExec: String
        let resolvedArgs: [String]
        if executable.hasPrefix("/") {
            resolvedExec = executable
            resolvedArgs = arguments
        } else {
            resolvedExec = "/usr/bin/env"
            resolvedArgs = [executable] + arguments
        }

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: resolvedExec)
            process.arguments = resolvedArgs
            process.environment = env
            if let cwd {
                process.currentDirectoryURL = URL(fileURLWithPath: cwd)
            }

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let once = OnceFlag()

            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timer.schedule(deadline: .now() + timeoutSeconds)
            timer.setEventHandler {
                guard once.tryClaim() else { return }
                if process.isRunning {
                    process.terminate()
                }
                let label = ([executable] + arguments).joined(separator: " ")
                continuation.resume(throwing: ShellError.timedOut(command: label, timeoutSeconds: timeoutSeconds))
            }
            timer.resume()

            process.terminationHandler = { proc in
                timer.cancel()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                guard once.tryClaim() else { return }

                let outStr = String(data: outData, encoding: .utf8) ?? ""
                let errStr = String(data: errData, encoding: .utf8) ?? ""
                continuation.resume(returning: CommandResult(
                    exitCode: proc.terminationStatus,
                    stdout: outStr,
                    stderr: errStr
                ))
            }

            do {
                try process.run()
            } catch {
                timer.cancel()
                guard once.tryClaim() else { return }
                let label = ([executable] + arguments).joined(separator: " ")
                continuation.resume(throwing: ShellError.launchFailed(command: label, message: error.localizedDescription))
            }
        }
    }
}
