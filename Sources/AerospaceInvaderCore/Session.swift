import Cocoa
import Foundation

/// A single user intent — whether it originated from a CLI argument or a global hotkey.
/// This is the seam AppDelegate, main.swift, and HotkeyManager all translate *into*,
/// so Session is the one place that decides what each intent does.
public enum UserIntent: Equatable {
    case runDaemon
    case showTabs
    case showExpanded
    case whichKey(mode: String)
    case hide
    case navigateBack
    case navigateForward
    case navigateToggle
    case toggleExpand
    case selectWorkspace(String)
}

public final class Session {
    private let api: AerospaceCommandExecutor
    private let navigator: WorkspaceNavigator
    private let hotkeyManager: HotkeyManager
    private let windowFactory: () -> WorkspaceWindow
    private let whichKeyFactory: (AerospaceCommandExecutor) -> WhichKeyWindow
    private var isDaemonProvider: () -> Bool
    private var request = 0
    public var workspaceWindow: WorkspaceWindow?
    public var whichKeyWindow: WhichKeyWindow?
    var finish: (Int32) -> Void = { status in
        if status != 0 { exit(status) }
        NSApp.terminate(nil)
    }

    func _setIsDaemonProvider(_ provider: @escaping () -> Bool) {
        isDaemonProvider = provider
    }

    public init(
        api: AerospaceCommandExecutor = AerospaceAPI.shared,
        navigator: WorkspaceNavigator? = nil,
        orderProvider: WorkspaceOrderProvider = OrderManager.shared,
        hotkeyManager: HotkeyManager = .shared,
        isDaemon: @escaping () -> Bool = { true },
        windowFactory: @escaping () -> WorkspaceWindow = { WorkspaceWindow() },
        whichKeyFactory: @escaping (AerospaceCommandExecutor) -> WhichKeyWindow = { WhichKeyWindow(api: $0) }
    ) {
        self.api = api
        self.navigator = navigator ?? WorkspaceNavigator(api: api, orderProvider: orderProvider)
        self.hotkeyManager = hotkeyManager
        self.isDaemonProvider = isDaemon
        self.windowFactory = windowFactory
        self.whichKeyFactory = whichKeyFactory
    }

    public func execute(_ intent: UserIntent) {
        request += 1
        switch intent {
        case .runDaemon: startDaemon()
        case .showTabs: present(.refresh)
        case .showExpanded: present(.refresh, expanded: true)
        case .whichKey(let mode): showWhichKey(mode: mode)
        case .hide: finish(0)
        case .navigateBack: present(.page(.backward))
        case .navigateForward: present(.page(.forward))
        case .navigateToggle: present(.toggle)
        case .toggleExpand: toggleExpand()
        case .selectWorkspace(let name): select(name)
        }
    }

    private func toggleExpand() {
        if let window = workspaceWindow, window.isVisible, !window.isFading {
            if window.mode == .compact { window.expand() } else { window.fadeOut() }
        } else {
            present(.refresh, expanded: true)
        }
    }

    private func select(_ name: String) {
        let ticket = request
        navigator.perform(.select(name)) { [weak self] result in
            guard let self, self.request == ticket else { return }
            if case .failure(let error) = result {
                self.fail(error)
                return
            }
            if self.isDaemonProvider() { self.workspaceWindow?.fadeOut() } else { self.finish(0) }
        }
    }

    private func startDaemon() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.api.ensureEnabled()
            DispatchQueue.main.async {
                switch result {
                case .success: self.registerHotkeys()
                case .failure(let error):
                    fputs("\(error)\n", stderr)
                    self.finish(EXIT_FAILURE)
                }
            }
        }
    }

    private func registerHotkeys() {
        hotkeyManager.onBack = { [weak self] in self?.execute(.navigateBack) }
        hotkeyManager.onForward = { [weak self] in self?.execute(.navigateForward) }
        hotkeyManager.onExpand = { [weak self] in self?.execute(.toggleExpand) }
        hotkeyManager.onToggle = { [weak self] in self?.execute(.navigateToggle) }
        guard hotkeyManager.register() else {
            fputs("No shortcuts registered. Check the configuration and other running daemons.\n", stderr)
            finish(EXIT_FAILURE)
            return
        }
        fputs("Daemon running.\n", stderr)
    }

    private func fail(_ error: Error) {
        fputs("\(error)\n", stderr)
        if !isDaemonProvider() { finish(EXIT_FAILURE) }
    }

    private func present(_ action: WorkspaceNavigator.Action, expanded: Bool = false) {
        let ticket = request
        navigator.perform(action) { [weak self] result in
            guard let self, self.request == ticket else { return }
            do {
                let state = try result.get()
                guard !state.workspaces.isEmpty else {
                    fputs("No occupied workspaces.\n", stderr)
                    if self.isDaemonProvider() { self.workspaceWindow?.fadeOut() } else { self.finish(0) }
                    return
                }
                let window = self.workspaceWindow ?? self.makeWorkspaceWindow()
                self.workspaceWindow = window
                if expanded {
                    window.showExpanded(workspaces: state.workspaces, current: state.focused)
                } else {
                    window.show(workspaces: state.workspaces, current: state.focused)
                }
            } catch {
                self.fail(error)
            }
        }
    }

    func makeWorkspaceWindow() -> WorkspaceWindow {
        let window = windowFactory()
        window.onSelectWorkspace = { [weak self] in self?.execute(.selectWorkspace($0)) }
        window.onOrderChanged = { [weak self] in self?.navigator.saveOrder($0) }
        window.onDismiss = { [weak self] in
            guard let self, !self.isDaemonProvider() else { return }
            self.navigator.afterPendingActions { self.finish(0) }
        }
        return window
    }

    private func showWhichKey(mode: String) {
        let ticket = request
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let bindings = self.api.getBindings(mode: mode)
            DispatchQueue.main.async {
                guard self.request == ticket else { return }
                guard let bindings, !bindings.isEmpty else {
                    self.fail(AerospaceError.commandFailed("No bindings available for mode '\(mode)'"))
                    return
                }
                let window = self.whichKeyFactory(self.api)
                self.whichKeyWindow = window
                if !window.show(mode: mode, bindings: bindings) { self.finish(EXIT_FAILURE) }
            }
        }
    }
}
