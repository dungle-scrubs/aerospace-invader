import Darwin
import Foundation

public class ProcessRunner {
    public let timeout: TimeInterval

    public init(timeout: TimeInterval = 5.0) {
        self.timeout = timeout
    }

    static func makeProcess(executable: String, arguments: [String], stdout: Pipe?) -> Process {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = stdout ?? FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        return task
    }

    static func decodeOutput(_ data: Data) -> String {
        String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Drain both streams on the caller's worker queue. A descendant may hold a pipe
    /// open after the direct child has exited, so EOF and exit share one deadline.
    func execute(executable: String, arguments: [String], captureOutput: Bool = true) throws -> String {
        let output = Pipe()
        let errors = Pipe()
        defer {
            for pipe in [output, errors] {
                try? pipe.fileHandleForWriting.close()
                try? pipe.fileHandleForReading.close()
            }
        }
        let task = Self.makeProcess(executable: executable, arguments: arguments, stdout: output)
        task.standardError = errors
        let exited = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in exited.signal() }
        let deadline = DispatchTime.now() + timeout
        do {
            try task.run()
        } catch {
            throw AerospaceError.commandFailed(error.localizedDescription)
        }
        let streams: [Data]
        do {
            streams = try drain([output, errors], until: deadline)
            guard exited.wait(timeout: deadline) == .success else { throw AerospaceError.timeout }
        } catch {
            if task.isRunning { kill(task.processIdentifier, SIGKILL) }
            throw error
        }
        guard task.terminationStatus == 0 else {
            let detail = Self.decodeOutput(streams[1])
            if detail.localizedCaseInsensitiveContains("AeroSpace server is disabled") { throw AerospaceError.disabled }
            let offline =
                detail.localizedCaseInsensitiveContains("Can't connect to AeroSpace server")
                || detail.localizedCaseInsensitiveContains("AeroSpace is not running")
            if offline { throw AerospaceError.notRunning }
            throw AerospaceError.commandFailed(detail.isEmpty ? "exit code \(task.terminationStatus)" : detail)
        }
        guard captureOutput else { return "" }
        guard let string = String(data: streams[0], encoding: .utf8) else {
            throw AerospaceError.commandFailed("Invalid UTF-8 output")
        }
        return string.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func drain(_ pipes: [Pipe], until deadline: DispatchTime) throws -> [Data] {
        var descriptors = pipes.map {
            pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        }
        var results = Array(repeating: Data(), count: pipes.count)
        var buffer = [UInt8](repeating: 0, count: 16384)
        while descriptors.contains(where: { $0.fd >= 0 }) {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline.uptimeNanoseconds else { throw AerospaceError.timeout }
            let millis = Int32(clamping: (deadline.uptimeNanoseconds - now + 999_999) / 1_000_000)
            let count = poll(&descriptors, nfds_t(pipes.count), millis)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw AerospaceError.commandFailed("Cannot poll command output") }
            for index in descriptors.indices where descriptors[index].revents != 0 {
                let size = read(descriptors[index].fd, &buffer, buffer.count)
                if size < 0 && errno == EINTR { continue }
                guard size >= 0 else { throw AerospaceError.commandFailed("Cannot read command output") }
                if size == 0 {
                    descriptors[index].fd = -1
                } else {
                    results[index].append(buffer, count: size)
                }
            }
        }
        return results
    }

    public func run(executable: String, arguments: [String], captureOutput: Bool = true) -> String? {
        do {
            return try execute(executable: executable, arguments: arguments, captureOutput: captureOutput)
        } catch {
            fputs("aerospace: \(error)\n", stderr)
            return nil
        }
    }

    public func fireAndForget(executable: String, arguments: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = self.run(executable: executable, arguments: arguments, captureOutput: false)
        }
    }
}

public final class StubProcessRunner: ProcessRunner {
    public var cannedOutput: [String: String] = [:]
    public var recordedCommands: [[String]] = []

    override func execute(executable: String, arguments: [String], captureOutput: Bool = true) throws -> String {
        recordedCommands.append(arguments)
        guard let response = cannedOutput[arguments.joined(separator: " ")] else {
            throw AerospaceError.commandFailed("Missing test fixture")
        }
        return response
    }

    public override func fireAndForget(executable: String, arguments: [String]) {
        _ = run(executable: executable, arguments: arguments, captureOutput: false)
    }
}
