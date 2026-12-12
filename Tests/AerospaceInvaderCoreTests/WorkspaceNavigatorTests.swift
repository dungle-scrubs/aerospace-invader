import Foundation
import Testing

@testable import AerospaceInvaderCore

@Suite("WorkspaceNavigator", .serialized)
struct WorkspaceNavigatorTests {

    // MARK: - Helpers

    /// Creates a navigator with mock dependencies and pre-populated state.
    private func makeNavigator(
        workspaces: [String] = ["A", "B", "C"],
        focused: String? = "B",
        savedOrder: [String]? = nil
    ) -> (WorkspaceNavigator, MockAerospaceAPI, MockOrderProvider) {
        let api = MockAerospaceAPI()
        api.workspacesWithFocus = (workspaces, focused)

        let order = MockOrderProvider()
        order.savedOrder = savedOrder ?? workspaces

        let navigator = WorkspaceNavigator(api: api, orderProvider: order)
        navigator.setStateForTesting(order: savedOrder ?? workspaces, focused: focused, previous: nil)

        return (navigator, api, order)
    }

    // MARK: - Back navigation

    @Test("back navigates to previous workspace")
    func backNavigatesToPrevious() async {
        let (navigator, api, _) = makeNavigator(focused: "B")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.back { order, current in
                #expect(current == "A")
                #expect(order == ["A", "B", "C"])
                continuation.resume()
            }
        }

        #expect(api.switchedWorkspaces.contains("A"))
    }

    @Test("back wraps around from first to last")
    func backWrapsAround() async {
        let (navigator, api, _) = makeNavigator(focused: "A")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.back { _, current in
                #expect(current == "C")
                continuation.resume()
            }
        }

        #expect(api.switchedWorkspaces.contains("C"))
    }

    @Test("back with single workspace stays on same")
    func backSingleWorkspace() async {
        let (navigator, api, _) = makeNavigator(workspaces: ["A"], focused: "A")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.back { _, current in
                #expect(current == "A")
                continuation.resume()
            }
        }

        #expect(api.switchedWorkspaces.contains("A"))
    }

    @Test("back with empty cache does not crash")
    @MainActor func backEmptyCache() {
        let (navigator, api, _) = makeNavigator(workspaces: [], focused: nil, savedOrder: [])
        navigator.resetForTesting()

        // Should not call completion synchronously when cache is empty
        var called = false
        navigator.back { _, _ in called = true }

        // The sync path should not have been called
        #expect(!called)
        #expect(api.switchedWorkspaces.isEmpty)
    }

    @Test("cold start with a populated system navigates on the async path")
    func coldStartNavigates() async {
        let api = MockAerospaceAPI()
        api.workspacesWithFocus = (["A", "B", "C"], "B")
        let order = MockOrderProvider()
        order.savedOrder = ["A", "B", "C"]
        let navigator = WorkspaceNavigator(api: api, orderProvider: order)
        navigator.resetForTesting()  // empty cache → exercises the background populate-then-navigate branch

        let current = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            navigator.forward { _, current in
                continuation.resume(returning: current)
            }
        }

        #expect(current == "C")
        #expect(api.switchedWorkspaces.contains("C"))
    }

    // MARK: - Forward navigation

    @Test("forward navigates to next workspace")
    func forwardNavigatesToNext() async {
        let (navigator, api, _) = makeNavigator(focused: "B")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.forward { _, current in
                #expect(current == "C")
                continuation.resume()
            }
        }

        #expect(api.switchedWorkspaces.contains("C"))
    }

    @Test("forward wraps around from last to first")
    func forwardWrapsAround() async {
        let (navigator, api, _) = makeNavigator(focused: "C")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.forward { _, current in
                #expect(current == "A")
                continuation.resume()
            }
        }

        #expect(api.switchedWorkspaces.contains("A"))
    }

    @Test("forward with single workspace stays on same")
    func forwardSingleWorkspace() async {
        let (navigator, api, _) = makeNavigator(workspaces: ["X"], focused: "X")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.forward { _, current in
                #expect(current == "X")
                continuation.resume()
            }
        }

        #expect(api.switchedWorkspaces.contains("X"))
    }

    // MARK: - Toggle

    @Test("toggle calls workspaceBackAndForth")
    func toggleCallsBackAndForth() async {
        let (navigator, api, _) = makeNavigator()
        await withCheckedContinuation { done in
            navigator.toggle { _, _ in done.resume() }
        }
        #expect(api.backAndForthCallCount == 1)
    }

    // MARK: - Sync navigation

    @Test("sync back returns correct result")
    func syncBack() {
        let (navigator, api, _) = makeNavigator(focused: "B")
        let result = navigator.back()
        #expect(result.current == "A")
        #expect(result.order == ["A", "B", "C"])
        #expect(api.switchedWorkspaces.contains("A"))
    }

    @Test("sync forward returns correct result")
    func syncForward() {
        let (navigator, api, _) = makeNavigator(focused: "B")
        let result = navigator.forward()
        #expect(result.current == "C")
        #expect(result.order == ["A", "B", "C"])
        #expect(api.switchedWorkspaces.contains("C"))
    }

    @Test("sync back wraps around")
    func syncBackWraps() {
        let (navigator, _, _) = makeNavigator(focused: "A")
        let result = navigator.back()
        #expect(result.current == "C")
    }

    @Test("sync forward wraps around")
    func syncForwardWraps() {
        let (navigator, _, _) = makeNavigator(focused: "C")
        let result = navigator.forward()
        #expect(result.current == "A")
    }

    @Test("sync navigation with empty workspaces returns empty")
    func syncEmptyWorkspaces() {
        let api = MockAerospaceAPI()
        api.workspacesWithFocus = ([], nil)
        let order = MockOrderProvider()
        let navigator = WorkspaceNavigator(api: api, orderProvider: order)

        let result = navigator.back()
        #expect(result.order.isEmpty)
        #expect(result.current == nil)
    }

    // MARK: - State management

    @Test("reset clears all state")
    func resetClearsAllState() {
        let (navigator, _, _) = makeNavigator()
        navigator.resetForTesting()

        let (order, focused, previous) = navigator.getStateForTesting()
        #expect(order.isEmpty)
        #expect(focused == nil)
        #expect(previous == nil)
    }

    @Test("navigation updates previous workspace tracking")
    func navigationTracksPrevious() async {
        let (navigator, _, _) = makeNavigator(focused: "B")

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            navigator.forward { _, _ in
                continuation.resume()
            }
        }

        let (_, _, previous) = navigator.getStateForTesting()
        #expect(previous == "B")
    }

    @Test("refreshCache adopts an externally-changed focus and records the previous")
    func refreshDetectsExternalSwitch() {
        let api = MockAerospaceAPI()
        // AeroSpace reports focus on C (e.g. the user switched via AeroSpace's own keybind)...
        api.workspacesWithFocus = (["A", "B", "C"], "C")
        let order = MockOrderProvider()
        order.savedOrder = ["A", "B", "C"]
        let navigator = WorkspaceNavigator(api: api, orderProvider: order)
        // ...while our cache still believes focus is on A.
        navigator.setStateForTesting(order: ["A", "B", "C"], focused: "A", previous: nil)

        navigator.refreshCache()

        let (_, focused, previous) = navigator.getStateForTesting()
        #expect(focused == "C")
        #expect(previous == "A")
    }

    @Test("A completed switch does not hide an external return to the previous workspace")
    func externalReturn() {
        let (navigator, api, _) = makeNavigator()
        #expect(navigator.forward().current == "C")
        navigator.refreshCache()
        #expect(navigator.getStateForTesting().focused == "C")
        #expect(navigator.getStateForTesting().previous == "B")
        api.workspacesWithFocus.focused = "B"
        navigator.refreshCache()
        #expect(navigator.getStateForTesting().focused == "B")
        #expect(navigator.forward().current == "C")
    }

    @Test("An empty active workspace clears remembered focus")
    func emptyFocus() {
        let (navigator, api, _) = makeNavigator()
        api.workspacesWithFocus.focused = nil
        #expect(navigator.forward().current == "A")
        api.workspacesWithFocus.focused = nil
        #expect(navigator.back().current == "C")
    }

    @Test("A separate process can reorder or empty workspaces before the next key")
    func externalReorder() {
        let (navigator, api, order) = makeNavigator(focused: "A")
        order.saveOrder(["A", "C", "B"])
        #expect(navigator.forward().current == "C")
        api.workspacesWithFocus = (["A", "B"], "A")
        #expect(navigator.back().current == "B")
        #expect(order.savedOrder == ["A", "B"])
    }

    @Test("A rejected switch never publishes the target")
    func rejected() async {
        let (navigator, api, _) = makeNavigator()
        api.rejectSwitch = true
        await withCheckedContinuation { done in
            navigator.perform(.page(.forward)) { result in
                if case .success = result { Issue.record("Rejected command reported success") }
                done.resume()
            }
        }
        #expect(navigator.getStateForTesting().focused == "B")
    }

    @Test("A suspended query finishes before later navigation and reorder")
    func serialActions() async {
        let (navigator, api, order) = makeNavigator(focused: "A")
        let resume = DispatchSemaphore(value: 0)
        await withCheckedContinuation { started in
            api.beforeRead = {
                started.resume()
                #expect(resume.wait(timeout: .now() + 3) == .success)
            }
            navigator.perform(.refresh) { _ in }
        }
        navigator.saveOrder(["A", "C", "B"])
        navigator.forward { _, _ in }
        navigator.back { _, _ in }
        resume.signal()
        await withCheckedContinuation { done in
            navigator.afterPendingActions { done.resume() }
        }
        #expect(order.savedOrder == ["A", "C", "B"])
        #expect(api.switchedWorkspaces == ["C", "A"])
    }

    // MARK: - Thread safety

    @Test("concurrent state access is safe")
    func concurrentStateAccessIsSafe() async {
        let (navigator, _, _) = makeNavigator()

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<100 {
                group.addTask {
                    if i % 3 == 0 {
                        navigator.setStateForTesting(
                            order: ["A", "B", "C"],
                            focused: ["A", "B", "C"][i % 3],
                            previous: ["A", "B", "C"][(i + 1) % 3]
                        )
                    } else {
                        _ = navigator.getStateForTesting()
                    }
                }
            }
        }

        let (order, _, _) = navigator.getStateForTesting()
        #expect(order.count == 3)
    }
}
