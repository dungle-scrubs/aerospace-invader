import Carbon.HIToolbox
import Cocoa

/// A popup overlay that shows the keybindings for an AeroSpace mode (e.g. service, resize).
/// Auto-dismisses when the user exits the mode or presses Escape/clicks outside.
public final class WhichKeyWindow: NSPanel {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var monitor: ModeMonitor?
    private var dismissing = false

    /// Reference to the aerospace API for mode polling.
    private let api: AerospaceCommandExecutor

    /// Creates a which-key window.
    /// - Parameter api: The aerospace API to use for fetching bindings and polling mode changes.
    public init(api: AerospaceCommandExecutor = AerospaceAPI.shared) {
        self.api = api
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        OverlayShell.configure(self)
        level = .popUpMenu
    }

    deinit {
        monitor?.stop()
        cleanupEventTap()
    }

    @discardableResult
    public func show(mode: String) -> Bool {
        guard let bindings = api.getBindings(mode: mode), !bindings.isEmpty else { return false }
        return show(mode: mode, bindings: bindings)
    }

    func show(mode: String, bindings: [String: String]) -> Bool {
        monitor?.stop()
        dismissing = false
        guard let screen = NSScreen.main else {
            fputs("No screen available for which-key.\n", stderr)
            return false
        }
        rebuildUI(groups: BindingFormatter.group(bindings), visible: screen.visibleFrame)
        makeKeyAndOrderFront(nil)
        setupEventTap()
        monitor = ModeMonitor(api: api, target: mode) { [weak self] failed in
            if failed { fputs("Cannot read the current AeroSpace mode. Closing which-key.\n", stderr) }
            self?.fadeOut(status: failed ? EXIT_FAILURE : 0)
        }
        monitor?.start()
        return true
    }

    // MARK: - Event Tap

    private func setupEventTap() {
        // Intentionally NOT tapping .keyDown: a session-wide keyboard tap would observe every
        // keystroke system-wide (a keylogger-shaped surface) just to catch Escape. Escape is
        // handled by this panel's keyDown override and by the mode-exit poll instead; the tap
        // watches only mouse-down, to dismiss on a click outside the overlay.
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo = userInfo else { return Unmanaged.passUnretained(event) }
            let window = Unmanaged<WhichKeyWindow>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .leftMouseDown || type == .rightMouseDown {
                DispatchQueue.main.async { window.fadeOut() }
            }

            return Unmanaged.passUnretained(event)
        }

        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        let eventMask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)

        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .listenOnly,
                eventsOfInterest: eventMask,
                callback: callback,
                userInfo: selfPointer
            )
        else {
            fputs("Failed to create event tap — accessibility permissions may be required\n", stderr)
            return
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)

        if let source = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    private func cleanupEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    /// Fades the window out, cleans up resources, and terminates the app. Delegates
    /// animation to `OverlayShell` so both overlays share one fade path.
    public func fadeOut() { fadeOut(status: 0) }

    private func fadeOut(status: Int32) {
        guard !dismissing else { return }
        dismissing = true
        monitor?.stop()
        monitor = nil
        cleanupEventTap()
        OverlayShell.fadeOut(self, duration: 0.15) {
            if status != 0 { exit(status) }
            NSApp.terminate(nil)
        }
    }

    // MARK: - UI

    func rebuildUI(groups: [BindingFormatter.Group], visible: CGRect) {
        let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let lineHeight: CGFloat = 20
        let headerHeight: CGFloat = 28
        let padding: CGFloat = 16
        let titleHeight: CGFloat = 28

        var totalLines = 0
        for g in groups { totalLines += g.items.count }

        let width: CGFloat = 360
        let height =
            titleHeight + CGFloat(totalLines) * lineHeight + CGFloat(groups.count) * (headerHeight + 8) + padding * 2

        let frame = Self.popupFrame(content: CGSize(width: width, height: height), visible: visible)
        setFrame(frame, display: false)

        let bg = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = Style.Overlay.background.cgColor
        bg.layer?.cornerRadius = Style.Overlay.whichKeyCornerRadius
        bg.layer?.borderColor = Style.Overlay.accentBorder.cgColor
        bg.layer?.borderWidth = Style.Overlay.whichKeyBorderWidth
        OverlayShell.installContent(bg, in: self, size: bg.frame.size)

        // Title
        let title = NSTextField(labelWithString: "AeroSpace")
        title.font = NSFont.monospacedSystemFont(ofSize: 15, weight: .semibold)
        title.textColor = Style.activeColor
        title.alignment = .center
        title.frame = NSRect(x: padding, y: height - padding - 20, width: width - padding * 2, height: 20)
        bg.addSubview(title)

        // Separator
        let sep = NSView(
            frame: NSRect(x: padding, y: height - padding - titleHeight, width: width - padding * 2, height: 1))
        sep.wantsLayer = true
        sep.layer?.backgroundColor = Style.separatorColor.cgColor
        bg.addSubview(sep)

        // Groups
        var yPos = height - padding - titleHeight - 8

        for group in groups {
            let header = NSTextField(labelWithString: group.category.rawValue)
            header.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            header.textColor = Style.inactiveColor
            yPos -= headerHeight
            header.frame = NSRect(x: padding, y: yPos, width: width - padding * 2, height: headerHeight)
            bg.addSubview(header)

            for item in group.items {
                yPos -= lineHeight

                let keyLabel = NSTextField(labelWithString: BindingFormatter.formatKey(item.key))
                keyLabel.font = font
                keyLabel.textColor = Style.keyColor
                keyLabel.frame = NSRect(x: padding + 8, y: yPos, width: 80, height: lineHeight)
                bg.addSubview(keyLabel)

                let cmdLabel = NSTextField(labelWithString: BindingFormatter.formatCmd(item.cmd))
                cmdLabel.font = font
                cmdLabel.textColor = Style.secondaryTextColor
                cmdLabel.lineBreakMode = .byTruncatingTail
                cmdLabel.frame = NSRect(x: padding + 100, y: yPos, width: width - padding - 108, height: lineHeight)
                bg.addSubview(cmdLabel)
            }

            yPos -= 8
        }
    }

    static func popupFrame(content: CGSize, visible: CGRect) -> CGRect {
        let margin = min(20, min(visible.width, visible.height) / 4)
        let available = visible.insetBy(dx: margin, dy: margin)
        let width = min(content.width, available.width)
        return CGRect(
            x: available.maxX - width, y: available.minY, width: width, height: min(content.height, available.height))
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            fadeOut()
        }
    }

    public override var canBecomeKey: Bool { true }
}

/// All scheduling and cancellation happen on the main queue. A poll cannot
/// schedule its successor until the blocking CLI query has returned.
final class ModeMonitor {
    private let api: AerospaceCommandExecutor
    private let target: String
    private let dismiss: (Bool) -> Void
    private let interval: TimeInterval
    private var failures = 0
    private var stopped = false
    private var started = false

    init(
        api: AerospaceCommandExecutor, target: String, interval: TimeInterval = 0.15, dismiss: @escaping (Bool) -> Void
    ) {
        self.api = api
        self.target = target
        self.interval = interval
        self.dismiss = dismiss
    }

    func start() {
        guard !started else { return }
        started = true
        schedule(after: 2 * interval)
    }

    func stop() { stopped = true }

    private func schedule(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopped else { return }
            let api = self.api
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let mode = api.getCurrentMode()
                DispatchQueue.main.async { [weak self] in self?.receive(mode) }
            }
        }
    }

    private func receive(_ mode: String?) {
        guard !stopped else { return }
        failures = mode == nil ? failures + 1 : 0
        if failures >= 3 || (mode != nil && mode != target) {
            stop()
            dismiss(mode == nil)
        } else {
            schedule(after: failures == 0 ? interval : 3 * interval)
        }
    }
}
