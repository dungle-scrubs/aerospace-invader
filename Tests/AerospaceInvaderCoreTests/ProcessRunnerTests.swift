import Darwin
import Foundation
import Testing

@testable import AerospaceInvaderCore

@Suite("Process runner", .serialized)
struct ProcessRunnerTests {
    @Test("Failed launches close their pipes")
    func missing() {
        func count() -> Int { (0..<512).filter { fcntl(Int32($0), F_GETFD) != -1 }.count }
        let runner = ProcessRunner()
        let before = count()
        for _ in 0..<24 {
            #expect(throws: AerospaceError.self) {
                try runner.execute(executable: "/nonexistent/invader-test", arguments: [])
            }
        }
        // Other suites may be running subprocesses or opening files in parallel.
        #expect(count() < before + 12)
    }

    @Test("The deadline covers descendants retaining stdout and a child that closes stdout early")
    func timeout() {
        for script in ["sleep 1 & echo done", "exec 1>&- 2>&-; exec sleep 1"] {
            let runner = ProcessRunner(timeout: 0.1)
            #expect(throws: AerospaceError.timeout) {
                try runner.execute(executable: "/bin/sh", arguments: ["-c", script])
            }
        }
    }

    @Test("Drain both pipes before waiting for child exit")
    func largeOutput() throws {
        let script = "head -c 262144 /dev/zero >&2; head -c 262144 /dev/zero"
        let out = try ProcessRunner().execute(executable: "/bin/sh", arguments: ["-c", script])
        #expect(out.utf8.count == 262144)
    }

    @Test("Nonzero status surfaces CLI errors")
    func status() {
        #expect(throws: AerospaceError.disabled) {
            try ProcessRunner().execute(
                executable: "/bin/sh", arguments: ["-c", "echo 'AeroSpace server is disabled' >&2; exit 1"])
        }
        #expect(throws: AerospaceError.commandFailed("exit code 1")) {
            try ProcessRunner().execute(executable: "/usr/bin/false", arguments: [])
        }
    }
}
