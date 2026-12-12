import Cocoa
import Testing

@testable import AerospaceInvaderCore

@Suite("Overlays", .serialized)
@MainActor struct OverlayTests {
    private let screen = CGRect(x: 100, y: 50, width: 1024, height: 768)

    @Test("The first key after a grid selection or drop uses the new neighbor")
    func callbacks() async {
        _ = NSApplication.shared
        for clicked in [true, false] {
            let api = MockAerospaceAPI()
            api.workspacesWithFocus = (["A", "B", "C"], "A")
            let order = MockOrderProvider()
            let navigator = WorkspaceNavigator(api: api, orderProvider: order)
            navigator.refreshCache()
            let session = Session(
                api: api, navigator: navigator, orderProvider: order,
                hotkeyManager: HotkeyManager(configProvider: MockConfigProvider()))
            let panel = session.makeWorkspaceWindow()
            if clicked { panel.onSelectWorkspace?("C") } else { panel.onOrderChanged?(["A", "C", "B"]) }
            let result = await withCheckedContinuation { done in
                navigator.forward { _, target in done.resume(returning: target) }
            }
            #expect(result == (clicked ? "A" : "C"))
            #expect(api.switchedWorkspaces == (clicked ? ["C", "A"] : ["C"]))
            #expect(!panel.isVisible)
        }
    }

    @Test("An empty list exits successfully, an unavailable service fails and neither makes a panel")
    func empty() async {
        for failing in [false, true] {
            for intent in [UserIntent.showTabs, .showExpanded] {
                let api = MockAerospaceAPI()
                api.ensureEnabledResult = .failure(.disabled)
                if failing { api.readError = .timeout }
                let order = MockOrderProvider()
                order.savedOrder = ["C", "A", "B"]
                let session = Session(
                    api: api, orderProvider: order,
                    hotkeyManager: HotkeyManager(configProvider: MockConfigProvider()), isDaemon: { false })
                let status = await withCheckedContinuation { done in
                    session.finish = { done.resume(returning: $0) }
                    session.execute(intent)
                }
                #expect(status == (failing ? EXIT_FAILURE : 0))
                #expect(session.workspaceWindow == nil)
                #expect(order.savedOrder == (failing ? ["C", "A", "B"] : []))
            }
        }
    }

    @Test("Only daemon startup attempts recovery")
    func launchModes() async {
        for mode in [AppMode.daemon, .whichkey, .tabs, .expand, .hide] {
            let api = MockAerospaceAPI()
            api.ensureEnabledResult = .failure(.disabled)
            api.readError = .disabled
            let delegate = AppDelegate(
                api: api, orderProvider: MockOrderProvider(),
                hotkeyManager: HotkeyManager(configProvider: MockConfigProvider()))
            delegate.mode = mode
            let status = await withCheckedContinuation { done in
                delegate.session.finish = { done.resume(returning: $0) }
                delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            }
            #expect(status == (mode == .hide ? 0 : EXIT_FAILURE))
            #expect(api.startupChecks == (mode == .daemon ? 1 : 0))
            #expect(delegate.workspaceWindow == nil)
            #expect(delegate.whichKeyWindow == nil)
        }
    }

    @Test("Closing a one-shot panel waits for its last drop to reach disk")
    func dropAndClose() async {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = PersistedState(directory: folder.path)
        let session = Session(
            api: MockAerospaceAPI(), orderProvider: OrderManager(persisted: disk),
            hotkeyManager: HotkeyManager(configProvider: MockConfigProvider()), isDaemon: { false })
        let panel = session.makeWorkspaceWindow()
        let status = await withCheckedContinuation { done in
            session.finish = { done.resume(returning: $0) }
            panel.onOrderChanged?(["C", "A", "B"])
            panel.onDismiss?()
        }
        #expect(status == 0)
        #expect(PersistedState(directory: folder.path).loadOrder() == ["C", "A", "B"])
    }

    @Test("The bar fits, has equal margins, and keeps the active pill visible")
    func compact() throws {
        for count in [1, 3, 32] {
            var config = WorkspaceDisplay.LayoutConfig.default
            config.outerPadding = 11
            let display = WorkspaceDisplay(
                workspaces: (0..<count).map(String.init), focused: String(count - 1),
                config: config, sizer: { _ in 42 })
            let frame = WindowLayout.compactWindowFrame(display: display, in: screen)
            #expect(screen.contains(frame))
            let frames = WindowLayout.compactFrames(display: display, width: frame.width)
            let left = try #require(frames.values.map(\.minX).min())
            let right = try #require(frames.values.map(\.maxX).max())
            #expect(frames[count - 1] != nil)
            #expect(left == frame.width - right)
            #expect(left >= config.outerPadding)
        }
    }

    @Test("Scrolling preserves grid coordinates and compact presentation resets input")
    func scrolling() throws {
        _ = NSApplication.shared
        let window = WorkspaceWindow()
        let names = (1...31).map(String.init)
        window.layout(names, current: "31", expanded: true, visible: screen)
        #expect(screen.contains(window.frame))
        let scroll = try #require(window.contentView as? NSScrollView)
        let doc = try #require(scroll.documentView)
        let tile = try #require(doc.subviews.compactMap { $0 as? WorkspaceItemView }.last)
        #expect(doc.visibleRect.intersects(tile.frame))
        #expect(!window.ignoresMouseEvents)
        #expect(window.level == .popUpMenu)
        let index = window.display.expandedGrid.index(
            forPoint: CGPoint(x: tile.frame.midX, y: tile.frame.midY),
            windowHeight: doc.bounds.height)
        #expect(index == 30)
        window.layout(names, current: "31", expanded: false, visible: screen)
        #expect(window.ignoresMouseEvents)
        #expect(window.level == .floating)
        #expect(window.mode == .compact)
        #expect(!window.isVisible)
    }

    @Test("A stale fade cannot dismiss a reopened panel")
    func reopen() async throws {
        _ = NSApplication.shared
        let window = WorkspaceWindow()
        var dismissed = false
        window.onDismiss = { dismissed = true }
        window.layout(["A"], current: "A", expanded: false, visible: screen)
        window.fadeOut()
        window.layout(["A"], current: "A", expanded: true, visible: screen)
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(!dismissed)
        #expect(window.mode == .expanded)
        #expect(window.alphaValue == 1)
    }

    @Test("Drag out and back, drop, click and unmatched release")
    func gestures() throws {
        _ = NSApplication.shared
        let panel = WorkspaceWindow()
        var clicks: [String] = []
        var orders: [[String]] = []
        panel.onOrderChanged = { orders.append($0) }
        panel.onSelectWorkspace = { clicks.append($0) }
        panel.layout(["A", "B", "C"], current: "A", expanded: true, visible: screen)
        let doc = try #require(panel.contentView)
        let tile = try #require(doc.subviews.compactMap { $0 as? WorkspaceItemView }.first)
        let x = tile.frame.midX
        let y = tile.frame.midY
        func mouse(_ type: NSEvent.EventType, _ dx: CGFloat) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: x + dx, y: y), modifierFlags: [],
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
                    pressure: 1))
        }
        tile.mouseUp(with: try mouse(.leftMouseUp, 0))
        #expect(clicks.isEmpty)
        tile.mouseDown(with: try mouse(.leftMouseDown, 0))
        tile.mouseDragged(with: try mouse(.leftMouseDragged, 112))
        #expect(panel.workspaces == ["B", "A", "C"])
        #expect(orders.isEmpty)
        tile.mouseDragged(with: try mouse(.leftMouseDragged, 0))
        tile.mouseUp(with: try mouse(.leftMouseUp, 0))
        #expect(clicks.isEmpty)
        #expect(orders.isEmpty)
        tile.mouseDown(with: try mouse(.leftMouseDown, 0))
        tile.mouseDragged(with: try mouse(.leftMouseDragged, 2))
        tile.mouseUp(with: try mouse(.leftMouseUp, 2))
        #expect(clicks == ["A"])
        tile.mouseDown(with: try mouse(.leftMouseDown, 0))
        tile.mouseDragged(with: try mouse(.leftMouseDragged, 112))
        tile.mouseDragged(with: try mouse(.leftMouseDragged, 224))
        tile.mouseUp(with: try mouse(.leftMouseUp, 224))
        #expect(clicks == ["A"])
        #expect(orders == [["B", "C", "A"]])
    }

    @Test("Long mode bindings scroll inside the visible frame")
    func popup() throws {
        _ = NSApplication.shared
        let window = WhichKeyWindow(api: MockAerospaceAPI())
        let bindings = Dictionary(uniqueKeysWithValues: (0..<50).map { ("key\($0)", "focus left") })
        window.rebuildUI(groups: BindingFormatter.group(bindings), visible: screen)
        #expect(screen.contains(window.frame))
        let scroll = try #require(window.contentView as? NSScrollView)
        let document = try #require(scroll.documentView)
        #expect(document.bounds.height > scroll.bounds.height)
        #expect(document.visibleRect.maxY == document.bounds.maxY)
    }

    @Test("Mode queries never overlap and stop after failure or mode exit")
    func polling() async throws {
        for failure in [true, false] {
            let api = MockAerospaceAPI()
            var calls = 0
            var active = 0
            var peak = 0
            let lock = NSLock()
            api.modeQuery = {
                lock.withLock {
                    calls += 1
                    active += 1
                    peak = max(peak, active)
                }
                Thread.sleep(forTimeInterval: 0.02)
                return lock.withLock {
                    active -= 1
                    return failure ? nil : "main"
                }
            }
            var dismissed: Bool?
            let monitor = ModeMonitor(api: api, target: "service", interval: 0.001) { dismissed = $0 }
            monitor.start()
            monitor.start()
            try await Task.sleep(nanoseconds: 300_000_000)
            #expect(dismissed == failure)
            #expect(lock.withLock { peak } == 1)
            #expect(lock.withLock { calls } == (failure ? 3 : 1))
            monitor.stop()
        }
    }
}
