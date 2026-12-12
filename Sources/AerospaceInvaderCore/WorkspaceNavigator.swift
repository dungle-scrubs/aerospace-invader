import Foundation

/// Every navigation reads the current focus and saved order on the same queue
/// that issues switches. A later request cannot publish before an earlier one.
public final class WorkspaceNavigator {
    public static let shared = WorkspaceNavigator()
    private let api: AerospaceCommandExecutor
    private let orderProvider: WorkspaceOrderProvider
    private let queue = DispatchQueue(label: "com.aerospace-invader.navigation", qos: .userInitiated)
    private var snapshot = WorkspaceSnapshot(workspaces: [], focused: nil)
    private var previous: String?

    public init(
        api: AerospaceCommandExecutor = AerospaceAPI.shared,
        orderProvider: WorkspaceOrderProvider = OrderManager.shared
    ) {
        self.api = api
        self.orderProvider = orderProvider
    }

    public enum NavigationDirection { case backward, forward }

    public struct NavigationIntent: Equatable {
        public let order: [String]
        public let target: String
        public let previous: String?
    }

    enum Action {
        case refresh
        case page(NavigationDirection)
        case toggle
        case select(String)
    }

    private func intent(_ direction: NavigationDirection) -> NavigationIntent? {
        let order = snapshot.workspaces
        guard !order.isEmpty else { return nil }
        let index: Int
        if let current = snapshot.focused, let position = order.firstIndex(of: current) {
            let step = direction == .forward ? 1 : -1
            index = (position + step + order.count) % order.count
        } else {
            index = direction == .forward ? 0 : order.count - 1
        }
        return NavigationIntent(order: order, target: order[index], previous: snapshot.focused)
    }

    public func resolve(_ direction: NavigationDirection) -> NavigationIntent? {
        queue.sync { intent(direction) }
    }

    private func publish(_ order: [String], focused: String?) {
        if snapshot.focused != focused { previous = snapshot.focused }
        snapshot = WorkspaceSnapshot(workspaces: order, focused: focused)
    }

    private func refresh() throws {
        let live = try api.readWorkspaces()
        publish(orderProvider.reconcile(with: live.workspaces), focused: live.focused)
    }

    private func apply(_ action: Action) throws -> WorkspaceSnapshot {
        switch action {
        case .refresh:
            try refresh()
        case .page(let direction):
            try refresh()
            if let next = intent(direction) {
                try api.select(next.target)
                publish(next.order, focused: next.target)
            }
        case .toggle:
            try api.toggleWorkspace()
            try refresh()
        case .select(let name):
            try api.select(name)
            publish(snapshot.workspaces, focused: name)
        }
        return snapshot
    }

    func perform(_ action: Action, completion: @escaping (Result<WorkspaceSnapshot, Error>) -> Void) {
        queue.async {
            let result = Result { try self.apply(action) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func saveOrder(_ order: [String]) {
        queue.async {
            self.orderProvider.saveOrder(order)
            self.publish(order, focused: self.snapshot.focused)
        }
    }

    /// Called before a one-shot panel exits so the last drop reaches disk.
    func afterPendingActions(_ completion: @escaping () -> Void) {
        queue.async { DispatchQueue.main.async { completion() } }
    }

    public func refreshCache() {
        queue.sync {
            do { try refresh() } catch { fputs("\(error)\n", stderr) }
        }
    }

    private func navigate(_ action: Action, _ completion: @escaping ([String], String?) -> Void) {
        perform(action) { result in
            switch result {
            case .success(let state): completion(state.workspaces, state.focused)
            case .failure(let error):
                fputs("\(error)\n", stderr)
                completion([], nil)
            }
        }
    }

    public func back(completion: @escaping ([String], String?) -> Void) {
        navigate(.page(.backward), completion)
    }

    public func forward(completion: @escaping ([String], String?) -> Void) {
        navigate(.page(.forward), completion)
    }

    public func toggle(completion: @escaping ([String], String?) -> Void) {
        navigate(.toggle, completion)
    }

    public func back() -> (order: [String], current: String?) { navigateSync(.backward) }
    public func forward() -> (order: [String], current: String?) { navigateSync(.forward) }

    private func navigateSync(_ direction: NavigationDirection) -> (order: [String], current: String?) {
        queue.sync {
            do {
                let state = try apply(.page(direction))
                return (state.workspaces, state.focused)
            } catch {
                fputs("\(error)\n", stderr)
                return ([], nil)
            }
        }
    }

    func resetForTesting() { setStateForTesting(order: [], focused: nil, previous: nil) }

    func setStateForTesting(order: [String], focused: String?, previous: String?) {
        queue.sync {
            snapshot = WorkspaceSnapshot(workspaces: order, focused: focused)
            self.previous = previous
        }
    }

    func getStateForTesting() -> (order: [String], focused: String?, previous: String?) {
        queue.sync { (snapshot.workspaces, snapshot.focused, previous) }
    }
}
