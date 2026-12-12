import Foundation

public enum AerospaceError: Error, CustomStringConvertible, Equatable {
    case notInstalled
    case notRunning
    case disabled
    case commandFailed(String)
    case timeout

    public var description: String {
        switch self {
        case .notInstalled:
            return "AeroSpace is not installed. Install it from https://github.com/nikitabobko/AeroSpace#installation"
        case .notRunning: return "AeroSpace is not running. Start AeroSpace and try again."
        case .disabled: return "AeroSpace is disabled. Enable it before continuing."
        case .commandFailed(let detail): return "AeroSpace command failed: \(detail)"
        case .timeout: return "AeroSpace command timed out."
        }
    }
}

public final class AerospaceAPI: AerospaceCommandExecutor {
    public static let shared = AerospaceAPI()
    private let resolver: BinaryResolver
    private let runner: ProcessRunner

    public init(resolver: BinaryResolver = BinaryResolver(), runner: ProcessRunner = ProcessRunner()) {
        self.resolver = resolver
        self.runner = runner
    }

    public var aerospacePath: String? { resolver.path }
    public var isInstalled: Bool { aerospacePath != nil }

    private func execute(_ arguments: [String]) throws -> String {
        guard let path = aerospacePath else { throw AerospaceError.notInstalled }
        return try runner.execute(executable: path, arguments: arguments)
    }

    /// Only daemon startup may enable AeroSpace. Confirm that it responds afterward.
    public func ensureEnabled() -> Result<Void, AerospaceError> {
        do {
            do {
                try checkFocus()
            } catch AerospaceError.disabled {
                _ = try execute(["enable", "on"])
                try checkFocus()
            }
            return .success(())
        } catch let error as AerospaceError {
            return .failure(error)
        } catch {
            return .failure(.commandFailed(error.localizedDescription))
        }
    }

    private func checkFocus() throws {
        guard try !execute(["list-workspaces", "--focused"]).isEmpty else {
            throw AerospaceError.commandFailed("Missing focused workspace")
        }
    }

    static let workspaceArguments = [
        "list-workspaces", "--monitor", "all", "--empty", "no",
        "--format", "%{workspace}%{workspace-is-focused}", "--json"
    ]

    public func readWorkspaces() throws -> WorkspaceSnapshot {
        try Self.parseWorkspaceOutput(execute(Self.workspaceArguments))
    }

    static func parseWorkspaceOutput(_ output: String) throws -> WorkspaceSnapshot {
        guard let rows = try? JSONDecoder().decode([Row].self, from: Data(output.utf8)),
            rows.allSatisfy({ !$0.workspace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
            Set(rows.map(\.workspace)).count == rows.count,
            rows.filter(\.focused).count <= 1
        else { throw AerospaceError.commandFailed("Invalid workspace list") }
        return WorkspaceSnapshot(workspaces: rows.map(\.workspace), focused: rows.first(where: \.focused)?.workspace)
    }

    public func select(_ workspace: String) throws {
        _ = try execute(["workspace", "--", workspace])
    }

    public func toggleWorkspace() throws {
        _ = try execute(["workspace-back-and-forth"])
    }

    public func getWorkspacesWithFocus() -> (workspaces: [String], focused: String?) {
        guard let snapshot = try? readWorkspaces() else { return ([], nil) }
        return (snapshot.workspaces, snapshot.focused)
    }

    public func getNonEmptyWorkspaces() -> [String] { getWorkspacesWithFocus().workspaces }
    public func getCurrentWorkspace() -> String? { getWorkspacesWithFocus().focused }

    public func switchToWorkspace(_ workspace: String) {
        guard let path = aerospacePath else { return }
        runner.fireAndForget(executable: path, arguments: ["workspace", "--", workspace])
    }

    public func workspaceBackAndForth() {
        guard let path = aerospacePath else { return }
        runner.fireAndForget(executable: path, arguments: ["workspace-back-and-forth"])
    }

    public func getBindings(mode: String) -> [String: String]? {
        do {
            let output = try execute(["config", "--get", "mode.\(mode).binding", "--json"])
            return try JSONDecoder().decode([String: String].self, from: Data(output.utf8))
        } catch {
            fputs("aerospace: \(error)\n", stderr)
            return nil
        }
    }

    public func getCurrentMode() -> String? {
        guard let mode = try? execute(["list-modes", "--current"]), !mode.isEmpty else { return nil }
        return mode
    }
}

private struct Row: Decodable {
    let workspace: String
    let focused: Bool
    enum CodingKeys: String, CodingKey {
        case workspace
        case focused = "workspace-is-focused"
    }
}
