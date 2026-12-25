import CoronaCore
import Foundation
import Testing

@Suite("SystemProcessRunner", .timeLimit(.minutes(1)))
struct SystemProcessRunnerTests {
    private let runner = SystemProcessRunner()

    /// A pipe holds about 64 KB, so a command that prints more blocks until someone reads it.
    @Test("Returns all output from commands that print more than a pipe can hold")
    func largeOutput() async throws {
        let result = try await runner.run(
            "/bin/sh",
            arguments: ["-c", "head -c 1000000 /dev/zero | tr '\\0' o; head -c 1000000 /dev/zero | tr '\\0' e >&2"],
            timeoutSeconds: 10
        )
        #expect(result.succeeded)
        #expect(result.stdout.utf8.count == 1_000_000)
        #expect(result.stderr.utf8.count == 1_000_000)
    }

    @Test("Kills a timed-out command that ignores SIGTERM")
    func timeoutKillsStubbornProcess() async throws {
        let pidFile = FileManager.default.temporaryDirectory.appendingPathComponent("corona-\(UUID().uuidString).pid")
        defer { try? FileManager.default.removeItem(at: pidFile) }

        await #expect(throws: ShellError.self) {
            _ = try await runner.run(
                "/bin/sh",
                arguments: ["-c", "trap '' TERM; echo $$ > \"$0\"; while :; do sleep 0.1; done", pidFile.path],
                timeoutSeconds: 1
            )
        }

        let text = try String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let pid = try #require(pid_t(text))
        defer { kill(pid, SIGKILL) }

        let deadline = Date().addingTimeInterval(6)
        while kill(pid, 0) == 0, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(kill(pid, 0) == -1, "process \(pid) is still running after its timeout")
    }

    @Test("Does not wait for a background child that keeps the output pipe open")
    func backgroundChildDoesNotBlock() async throws {
        let start = Date()
        let result = try await runner.run(
            "/bin/sh",
            arguments: ["-c", "sleep 8 & echo done"],
            timeoutSeconds: 20
        )
        #expect(result.stdout == "done\n")
        #expect(Date().timeIntervalSince(start) < 6)
    }

    @Test("Reports exit code, stderr, and launch failures")
    func exitCodeAndLaunchFailure() async throws {
        let result = try await runner.run("/bin/sh", arguments: ["-c", "echo oops >&2; exit 3"], timeoutSeconds: 10)
        #expect(result == CommandResult(exitCode: 3, stdout: "", stderr: "oops\n"))

        await #expect(throws: ShellError.self) {
            _ = try await runner.run("/nonexistent/corona-test", arguments: [], timeoutSeconds: 5)
        }
    }
}
