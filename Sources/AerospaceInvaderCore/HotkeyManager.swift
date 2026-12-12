import Carbon.HIToolbox
import Foundation

/// Registers global hotkeys via Carbon Event APIs and dispatches callbacks on the main thread.
/// Uses debouncing to prevent rapid-fire navigation from concurrent key presses.
public final class HotkeyManager {
    /// Identifies which navigation action a registered hotkey triggers, and owns
    /// each action's id, log label, and which `Config` binding drives it.
    private enum HotkeyAction: UInt32, CaseIterable {
        case back = 1
        case forward = 2
        case expand = 3
        case toggle = 4

        /// Human-readable role, used in the registration log line.
        var label: String {
            switch self {
            case .back: return "back"
            case .forward: return "forward"
            case .expand: return "expand"
            case .toggle: return "toggle"
            }
        }

        /// The configured binding for this action.
        func binding(in config: Config) -> HotkeyConfig {
            switch self {
            case .back: return config.back
            case .forward: return config.forward
            case .expand: return config.expand
            case .toggle: return config.toggle
            }
        }
    }

    /// Shared singleton for production use.
    public static let shared = HotkeyManager()

    private var hotkeyRefs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?

    /// Retained dispatch sources for SIGTERM/SIGINT cleanup handlers.
    private var signalSources: [DispatchSourceSignal] = []

    /// Callback for the "back" hotkey.
    public var onBack: (() -> Void)?
    /// Callback for the "forward" hotkey.
    public var onForward: (() -> Void)?
    /// Callback for the "expand" hotkey.
    public var onExpand: (() -> Void)?
    /// Callback for the "toggle" hotkey.
    public var onToggle: (() -> Void)?

    /// Minimum interval between hotkey dispatches (prevents rapid-fire navigation).
    private let debounceInterval: TimeInterval = 0.08
    /// Timestamp of the last dispatched hotkey callback.
    private var lastDispatchTime: TimeInterval = 0

    private let configProvider: ConfigurationProvider

    /// Creates a hotkey manager.
    /// - Parameter configProvider: Source of hotkey configuration (default: `ConfigManager.shared`).
    public init(configProvider: ConfigurationProvider = ConfigManager.shared) {
        self.configProvider = configProvider
    }

    /// Registers all hotkeys from the current configuration and installs the event handler.
    @discardableResult
    public func register() -> Bool {
        if handlerRef != nil { return !hotkeyRefs.isEmpty }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))

        let handler: EventHandlerUPP = { _, event, userData -> OSStatus in
            // Recover the registering instance from userData rather than reaching for the
            // singleton, so an injected (non-shared) manager receives its own callbacks.
            guard let userData = userData else { return noErr }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()

            var hotkeyID = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkeyID)

            let now = ProcessInfo.processInfo.systemUptime

            // Debounce: skip if fired too recently
            guard now - manager.lastDispatchTime >= manager.debounceInterval else {
                return noErr
            }
            manager.lastDispatchTime = now

            DispatchQueue.main.async {
                guard let action = HotkeyAction(rawValue: hotkeyID.id) else { return }
                manager.dispatch(action)
            }
            return noErr
        }

        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPointer, &handlerRef)
        guard status == noErr else {
            fputs("Cannot install hotkey handler (Carbon \(status))\n", stderr)
            return false
        }

        let summary = Self.registerBindings(configProvider.config) { key, mask, id in
            let hotkeyID = EventHotKeyID(signature: OSType(0x4B56_5354), id: id)
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(key, mask, hotkeyID, GetApplicationEventTarget(), 0, &ref)
            guard result == noErr, let ref else { return result == noErr ? OSStatus(paramErr) : result }
            self.hotkeyRefs.append(ref)
            return noErr
        }
        guard !summary.isEmpty else {
            unregister()
            return false
        }
        fputs("Hotkeys registered: \(summary.joined(separator: ", "))\n", stderr)
        installSignalHandlers()
        return true
    }

    static func registerBindings(_ config: Config, register: (UInt32, UInt32, UInt32) -> OSStatus) -> [String] {
        var claimed: [UInt64: String] = [:]
        var success: [String] = []
        for action in HotkeyAction.allCases {
            let binding = action.binding(in: config)
            guard let key = KeyLexicon.keyCode(for: binding.key) else {
                fputs("Skipping \(action.label): unknown key '\(binding.key)'\n", stderr)
                continue
            }
            if let unknown = binding.modifiers.first(where: { Modifier(name: $0) == nil }) {
                fputs("Skipping \(action.label): unknown modifier '\(unknown)'\n", stderr)
                continue
            }
            let mask = KeyLexicon.modifierMask(for: binding.modifiers)
            let combination = UInt64(mask) << 32 | UInt64(key)
            if let other = claimed[combination] {
                fputs("Skipping \(action.label): same shortcut as \(other)\n", stderr)
                continue
            }
            claimed[combination] = action.label
            let result = register(key, mask, action.rawValue)
            guard result == noErr else {
                fputs("Cannot register \(action.label) (Carbon \(result)). Check for a shortcut conflict.\n", stderr)
                continue
            }
            success.append("\(KeyLexicon.hotkeyDescription(binding)) (\(action.label))")
        }
        return success
    }

    /// Invokes the callback bound to a hotkey action (read live, so reassignment takes effect).
    private func dispatch(_ action: HotkeyAction) {
        switch action {
        case .back: onBack?()
        case .forward: onForward?()
        case .expand: onExpand?()
        case .toggle: onToggle?()
        }
    }

    public func unregister() {
        for ref in hotkeyRefs { UnregisterEventHotKey(ref) }
        hotkeyRefs.removeAll()
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
        for source in signalSources { source.cancel() }
        signalSources.removeAll()
    }

    /// Installs SIGTERM and SIGINT handlers to clean up hotkeys on forced termination.
    /// Uses `DispatchSource` signal handling so cleanup runs on the main queue in a normal
    /// context — not inside an async-signal handler, where `UnregisterEventHotKey`, array
    /// mutation, and `exit()` are all unsafe to call.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.unregister()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
