import Cocoa

/// A command mode the app can launch in, parsed from the first CLI argument.
public enum AppMode: String {
    case daemon, tabs, expand, whichkey, hide
}

/// Only daemon startup may try to enable AeroSpace.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The workspace OSD window (proxied from Session for backward compatibility).
    public var workspaceWindow: WorkspaceWindow? {
        get { session.workspaceWindow }
        set { session.workspaceWindow = newValue }
    }
    /// The which-key popup (proxied from Session).
    public var whichKeyWindow: WhichKeyWindow? {
        get { session.whichKeyWindow }
        set { session.whichKeyWindow = newValue }
    }

    /// The command mode to execute.
    public var mode: AppMode = .daemon
    /// Optional argument for the mode (e.g. mode name for whichkey).
    public var modeArg: String?
    /// Whether the app is running as a persistent daemon.
    public var isDaemon: Bool { mode == .daemon }

    private let hotkeyManager: HotkeyManager
    let session: Session

    /// Creates an AppDelegate with injected dependencies.
    /// - Parameters:
    ///   - api: Aerospace command executor (default: shared singleton).
    ///   - navigator: Defaults to a navigator with this delegate's API and order provider.
    ///   - orderProvider: Order persistence (default: shared singleton).
    ///   - hotkeyManager: Hotkey manager (default: shared singleton).
    ///   - windowFactory: Factory for OSD windows (for testing).
    ///   - whichKeyFactory: Factory for which-key windows (for testing).
    public init(
        api: AerospaceCommandExecutor = AerospaceAPI.shared,
        navigator: WorkspaceNavigator? = nil,
        orderProvider: WorkspaceOrderProvider = OrderManager.shared,
        hotkeyManager: HotkeyManager = .shared,
        windowFactory: @escaping () -> WorkspaceWindow = { WorkspaceWindow() },
        whichKeyFactory: @escaping (AerospaceCommandExecutor) -> WhichKeyWindow = { WhichKeyWindow(api: $0) }
    ) {
        self.hotkeyManager = hotkeyManager
        self.session = Session(
            api: api,
            navigator: navigator,
            orderProvider: orderProvider,
            hotkeyManager: hotkeyManager,
            isDaemon: { false },
            windowFactory: windowFactory,
            whichKeyFactory: whichKeyFactory
        )
        super.init()
        // Rebind isDaemon to reflect the live delegate state, not a captured constant.
        self.session._setIsDaemonProvider { [weak self] in self?.isDaemon ?? false }
    }

    // MARK: - App Lifecycle

    public func applicationDidFinishLaunching(_ notification: Notification) {
        switch mode {
        case .daemon: session.execute(.runDaemon)
        case .tabs: session.execute(.showTabs)
        case .expand: session.execute(.showExpanded)
        case .whichkey: session.execute(.whichKey(mode: modeArg ?? "service"))
        case .hide: session.execute(.hide)
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !isDaemon
    }

    public func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager.unregister()
    }
}
