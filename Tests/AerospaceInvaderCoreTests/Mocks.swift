import Foundation

@testable import AerospaceInvaderCore

// MARK: - Mock AerospaceCommandExecutor

/// Mock implementation of `AerospaceCommandExecutor` for unit testing.
/// Records all calls for assertion and returns configurable values.
final class MockAerospaceAPI: AerospaceCommandExecutor {
    var isInstalled: Bool = true

    var startupChecks = 0
    var ensureEnabledResult: Result<Void, AerospaceError> = .success(())
    var workspacesWithFocus: (workspaces: [String], focused: String?) = ([], nil)
    var rejectSwitch = false
    var readError: AerospaceError?
    var beforeRead: (() -> Void)?
    var currentMode: String? = "main"
    var modeQuery: (() -> String?)?
    var bindings: [String: String]?

    /// Records every workspace switch request.
    var switchedWorkspaces: [String] = []
    /// Number of times `workspaceBackAndForth` was called.
    var backAndForthCallCount = 0

    func ensureEnabled() -> Result<Void, AerospaceError> {
        startupChecks += 1
        return ensureEnabledResult
    }

    func readWorkspaces() throws -> WorkspaceSnapshot {
        let before = beforeRead
        beforeRead = nil
        before?()
        if let readError { throw readError }
        return WorkspaceSnapshot(workspaces: workspacesWithFocus.workspaces, focused: workspacesWithFocus.focused)
    }

    func select(_ workspace: String) throws {
        if rejectSwitch { throw AerospaceError.commandFailed("rejected") }
        switchToWorkspace(workspace)
    }

    func getWorkspacesWithFocus() -> (workspaces: [String], focused: String?) {
        workspacesWithFocus
    }

    func getNonEmptyWorkspaces() -> [String] {
        workspacesWithFocus.workspaces
    }

    func getCurrentWorkspace() -> String? {
        workspacesWithFocus.focused
    }

    func switchToWorkspace(_ workspace: String) {
        switchedWorkspaces.append(workspace)
        // Simulate AeroSpace actually switching
        workspacesWithFocus.focused = workspace
    }

    func workspaceBackAndForth() {
        backAndForthCallCount += 1
    }

    func getBindings(mode: String) -> [String: String]? {
        bindings
    }

    func getCurrentMode() -> String? {
        if let modeQuery { return modeQuery() }
        return currentMode
    }
}

// MARK: - Mock WorkspaceOrderProvider

/// Mock implementation of `WorkspaceOrderProvider` for unit testing.
/// Uses an in-memory array instead of file I/O.
final class MockOrderProvider: WorkspaceOrderProvider {
    var savedOrder: [String] = []
    var saveCount = 0

    func loadOrder() -> [String] {
        savedOrder
    }

    func saveOrder(_ order: [String]) {
        savedOrder = order
        saveCount += 1
    }

    func mergeWithCurrent(_ current: [String]) -> [String] {
        OrderManager.merge(saved: savedOrder, current: current)
    }

    func reconcile(with current: [String]) -> [String] {
        let order = mergeWithCurrent(current)
        saveOrder(order)
        return order
    }
}

// MARK: - Mock ConfigurationProvider

/// Mock implementation of `ConfigurationProvider` for unit testing.
final class MockConfigProvider: ConfigurationProvider {
    var config: Config = .default
}
