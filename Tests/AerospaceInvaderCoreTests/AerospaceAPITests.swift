import Foundation
import Testing

@testable import AerospaceInvaderCore

@Suite("AerospaceAPI")
struct AerospaceAPITests {

    // MARK: - Error descriptions

    @Test("notInstalled error has descriptive message")
    func notInstalledDescription() {
        let error = AerospaceError.notInstalled
        #expect(error.description.contains("not installed"))
        #expect(error.description.contains("github.com/nikitabobko/AeroSpace"))
    }

    @Test("notRunning error has descriptive message")
    func notRunningDescription() {
        let error = AerospaceError.notRunning
        #expect(error.description.contains("not running"))
    }

    @Test("commandFailed error includes detail")
    func commandFailedDescription() {
        let error = AerospaceError.commandFailed("workspace not found")
        #expect(error.description.contains("workspace not found"))
    }

    @Test("timeout error has descriptive message")
    func timeoutDescription() {
        let error = AerospaceError.timeout
        #expect(error.description.contains("timed out"))
    }

    private func makeAPI(_ runner: ProcessRunner) -> AerospaceAPI {
        let resolver = BinaryResolver()
        resolver.setPathForTesting("/usr/bin/false")
        return AerospaceAPI(resolver: resolver, runner: runner)
    }

    @Test("JSON keeps punctuation, whitespace and names containing delimiters")
    func parseFocused() throws {
        let runner = StubProcessRunner()
        let api = makeAPI(runner)
        let names =
            #" [{"workspace":"A","workspace-is-focused":false},{"workspace":" B|C ","workspace-is-focused":true}] "#
        runner.cannedOutput[AerospaceAPI.workspaceArguments.joined(separator: " ")] = names
        let result = try api.readWorkspaces()
        #expect(result.workspaces == ["A", " B|C "])
        #expect(result.focused == " B|C ")
        #expect(
            runner.recordedCommands == [
                [
                    "list-workspaces", "--monitor", "all", "--empty", "no",
                    "--format", "%{workspace}%{workspace-is-focused}", "--json"
                ]
            ])
    }

    @Test("A successful empty result differs from missing data")
    func parseEmpty() throws {
        let empty = try AerospaceAPI.parseWorkspaceOutput("[]")
        #expect(empty.workspaces.isEmpty)
        #expect(empty.focused == nil)
        let occupied = try AerospaceAPI.parseWorkspaceOutput(#"[{"workspace":"A","workspace-is-focused":false}]"#)
        #expect(occupied.focused == nil)
        #expect(occupied.workspaces == ["A"])
    }

    @Test("Invalid responses leave the last good file and cache intact")
    func preserveOrder() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let disk = PersistedState(directory: url.path)
        let runner = StubProcessRunner()
        let navigator = WorkspaceNavigator(api: makeAPI(runner), orderProvider: OrderManager(persisted: disk))
        let key = AerospaceAPI.workspaceArguments.joined(separator: " ")
        disk.saveOrder(["C", "A", "B"])
        let good =
            #"[{"workspace":"A","workspace-is-focused":true},{"workspace":"B","workspace-is-focused":false},{"workspace":"C","workspace-is-focused":false}]"#
        runner.cannedOutput[key] = good
        navigator.refreshCache()
        let path = URL(fileURLWithPath: disk.orderFilePath)
        let bytes = try Data(contentsOf: path)
        for raw: String? in [
            nil, "", "invalid", #"[{"workspace":"A","workspace-is-focused":true},{}]"#,
            #"[{"workspace":"A","workspace-is-focused":true},{"workspace":"B","workspace-is-focused":true}]"#,
            #"[{"workspace":"","workspace-is-focused":false}]"#,
            #"[{"workspace":"A","workspace-is-focused":true},{"workspace":"A","workspace-is-focused":false}]"#
        ] {
            runner.cannedOutput[key] = raw
            navigator.refreshCache()
            #expect(try Data(contentsOf: path) == bytes)
            #expect(navigator.getStateForTesting().order == ["C", "A", "B"])
            #expect(navigator.getStateForTesting().focused == "A")
        }
        runner.cannedOutput[key] = good
        navigator.refreshCache()
        #expect(disk.loadOrder() == ["C", "A", "B"])
        runner.cannedOutput[key] = "[]"
        navigator.refreshCache()
        #expect(disk.loadOrder().isEmpty)
    }

    @Test("Only a disabled daemon triggers enable, followed by a second health check")
    func startup() {
        let runner = ScriptRunner()
        let api = makeAPI(runner)
        for error in [AerospaceError.timeout, .notRunning, .commandFailed("other")] {
            runner.responses = [.failure(error)]
            runner.commands = []
            #expect(throws: error) { try api.ensureEnabled().get() }
            #expect(runner.commands == [["list-workspaces", "--focused"]])
        }
        runner.commands = []
        runner.responses = [.failure(.disabled), .success(""), .failure(.timeout)]
        #expect(throws: AerospaceError.timeout) { try api.ensureEnabled().get() }
        #expect(
            runner.commands == [
                ["list-workspaces", "--focused"], ["enable", "on"], ["list-workspaces", "--focused"]
            ])
    }

    @Test("Commands record success, failure and the exact workspace name")
    func commands() throws {
        let runner = StubProcessRunner()
        let api = makeAPI(runner)
        runner.cannedOutput["workspace -- -B"] = ""
        try api.select("-B")
        #expect(throws: AerospaceError.self) { try api.toggleWorkspace() }
        #expect(runner.recordedCommands == [["workspace", "--", "-B"], ["workspace-back-and-forth"]])
    }
}

private final class ScriptRunner: ProcessRunner {
    var commands: [[String]] = []
    var responses: [Result<String, AerospaceError>] = []
    override func execute(executable: String, arguments: [String], captureOutput: Bool = true) throws -> String {
        commands.append(arguments)
        guard !responses.isEmpty else { throw AerospaceError.commandFailed("unexpected call") }
        return try responses.removeFirst().get()
    }
}
