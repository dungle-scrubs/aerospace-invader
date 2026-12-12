import Carbon.HIToolbox
import Cocoa

/// The main workspace OSD — displays non-empty workspaces as a compact pill bar
/// or an expanded grid with drag-to-reorder support.
public final class WorkspaceWindow: NSPanel {
    /// Display mode for the window.
    public enum Mode { case compact, expanded }

    /// Deep display module that owns ordering, focus, mode, and every frame. The window
    /// is a thin adapter that renders the display's state and forwards intents back into it.
    public let display: WorkspaceDisplay

    /// Ordered workspace names currently displayed. Proxies to `display.state`.
    public var workspaces: [String] {
        get { display.state.workspaces }
        set { display.update(workspaces: newValue, focused: display.state.focused) }
    }
    /// Name of the currently focused workspace. Proxies to `display.state`.
    public var currentWorkspace: String? {
        get { display.state.focused }
        set { display.update(workspaces: display.state.workspaces, focused: newValue) }
    }
    /// Whether the window is in compact or expanded mode. Proxies to `display.state`.
    public var mode: Mode {
        get { display.state.mode }
        set {
            if newValue == .expanded { display.expand() } else { display.collapse() }
        }
    }

    /// Called when the user selects a workspace (click/tap).
    public var onSelectWorkspace: ((String) -> Void)?
    /// Called when the user reorders workspaces via drag.
    public var onOrderChanged: (([String]) -> Void)?
    /// Called when the window collapses from expanded back to compact.
    public var onCollapse: (() -> Void)?
    /// Called after the window finishes fading out. One-shot (non-daemon) invocations use this
    /// to terminate the process, which otherwise lingers because hiding a window never closes it.
    public var onDismiss: (() -> Void)?

    private var itemViews: [WorkspaceItemView] = []
    private var backgroundView: NSView
    private var closeButton: NSButton?
    private var clickOutsideMonitor: Any?

    /// Deep collaborators — the window is a thin compositor.
    private let autoHide: AutoHidePolicy
    private let drag: DragCoordinator
    private var draggingView: WorkspaceItemView?

    private var presentation = 0
    private(set) var isFading = false
    private var originalOrder: [String]?

    /// Creates a window backed by the given display. When no display is provided a
    /// default one is created so existing call sites remain unbroken.
    /// - Parameters:
    ///   - display: The display model to render.
    ///   - autoHide: Injected hide policy (for tests). Defaults to 1.5s.
    public init(display: WorkspaceDisplay = WorkspaceDisplay(), autoHide: AutoHidePolicy = AutoHidePolicy()) {
        self.display = display
        self.autoHide = autoHide
        self.drag = DragCoordinator(display: display)
        backgroundView = NSView(frame: .zero)

        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        OverlayShell.configure(self)
        level = .floating
        ignoresMouseEvents = true
    }

    deinit {
        autoHide.cancel()
        removeClickOutsideMonitor()
    }

    public override var canBecomeKey: Bool { mode == .expanded }
    public override var canBecomeMain: Bool { false }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) && mode == .expanded {
            fadeOut()
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: - Show / Hide

    public func show(workspaces: [String], current: String?, autoHide: Bool = true) {
        present(workspaces, current: current, expanded: false)
        if autoHide && !workspaces.isEmpty {
            self.autoHide.schedule { [weak self] in self?.fadeOut() }
        }
    }

    public func showExpanded(workspaces: [String], current: String?) {
        present(workspaces, current: current, expanded: true)
    }

    public func expand() { showExpanded(workspaces: workspaces, current: currentWorkspace) }

    public func collapse() {
        show(workspaces: workspaces, current: currentWorkspace)
        onCollapse?()
    }

    private func prepareForPresentation(expanded: Bool) {
        presentation += 1
        isFading = false
        autoHide.cancel()
        removeClickOutsideMonitor()
        cancelDrag()
        alphaValue = 1
        mode = expanded ? .expanded : .compact
        ignoresMouseEvents = !expanded
        level = expanded ? .popUpMenu : .floating
    }

    private func present(_ names: [String], current: String?, expanded: Bool) {
        guard !names.isEmpty, let visible = NSScreen.main?.visibleFrame else {
            fadeOut()
            return
        }
        layout(names, current: current, expanded: expanded, visible: visible)
        if expanded {
            makeKeyAndOrderFront(nil)
            installClickOutsideMonitor()
        } else {
            orderFrontRegardless()
        }
    }

    func layout(_ names: [String], current: String?, expanded: Bool, visible: CGRect) {
        prepareForPresentation(expanded: expanded)
        display.update(workspaces: names, focused: current)
        rebuildViews()
        if expanded { layoutExpanded(in: visible) } else { layoutCompact(in: visible) }
    }

    public func fadeOut() {
        guard !isFading else { return }
        isFading = true
        let ticket = presentation
        autoHide.cancel()
        cancelDrag()
        removeClickOutsideMonitor()
        ignoresMouseEvents = true
        level = .floating
        OverlayShell.fadeOut(
            self, stillCurrent: { [weak self] in self?.presentation == ticket },
            completion: { [weak self] in
                guard let self else { return }
                self.isFading = false
                self.display.collapse()
                self.onDismiss?()
            })
    }

    // MARK: - Click Outside Monitor

    private func installClickOutsideMonitor() {
        removeClickOutsideMonitor()
        clickOutsideMonitor = OverlayShell.installClickOutsideMonitor(for: self) { [weak self] in
            guard let self = self, self.mode == .expanded else { return }
            self.fadeOut()
        }
    }

    private func removeClickOutsideMonitor() {
        OverlayShell.removeMonitor(clickOutsideMonitor)
        clickOutsideMonitor = nil
    }

    // MARK: - View Hierarchy

    private func rebuildViews() {
        itemViews.forEach { $0.removeFromSuperview() }
        itemViews.removeAll()
        closeButton?.removeFromSuperview()
        closeButton = nil
        backgroundView.removeFromSuperview()

        // Create background
        backgroundView = NSView(frame: .zero)
        backgroundView.wantsLayer = true
        backgroundView.layer?.backgroundColor = Style.Overlay.background.cgColor
        backgroundView.layer?.cornerRadius = Style.Overlay.cornerRadius
        backgroundView.layer?.borderColor = Style.Overlay.border.cgColor
        backgroundView.layer?.borderWidth = Style.Overlay.borderWidth

        // Create close button (hidden initially, shown in expanded mode)
        let btn = NSButton(frame: NSRect(x: 8, y: 0, width: 16, height: 16))
        btn.bezelStyle = .circular
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.backgroundColor = Style.closeButtonColor.cgColor
        btn.layer?.cornerRadius = 8
        btn.title = ""
        btn.target = self
        btn.action = #selector(closeButtonClicked)
        btn.isHidden = true
        backgroundView.addSubview(btn)
        closeButton = btn

        // Create item views — drag state owned by DragCoordinator
        for (i, ws) in workspaces.enumerated() {
            let item = WorkspaceItemView(workspace: ws, index: i)
            item.isActive = (ws == currentWorkspace)
            item.isExpanded = (mode == .expanded)
            item.updateAppearance()

            item.onClick = { [weak self] ws in
                self?.onSelectWorkspace?(ws)
            }
            item.onDragStart = { [weak self, weak item] in
                self?.originalOrder = self?.workspaces
                self?.draggingView = item
                if let idx = item?.index { self?.drag.begin(at: idx) }
            }
            item.onDragMove = { [weak self] pt in
                self?.handleDragMove(to: pt)
            }
            item.onDragEnd = { [weak self] in
                self?.handleDragEnd()
            }

            backgroundView.addSubview(item)
            itemViews.append(item)
        }
    }

    @objc private func closeButtonClicked() {
        fadeOut()
    }

    // MARK: - Layout — delegated to WindowLayout (pure geometry)

    private func layoutCompact(in visible: CGRect) {
        let frame = WindowLayout.compactWindowFrame(display: display, in: visible)
        setFrame(frame, display: false)
        contentView = backgroundView
        let frames = WindowLayout.compactFrames(display: display, width: frame.width)
        for item in itemViews {
            item.isHidden = frames[item.index] == nil
            if let rect = frames[item.index] { item.frame = rect }
        }
    }

    private func layoutExpanded(in visible: CGRect) {
        guard let frame = WindowLayout.expandedWindowFrame(display: display, in: visible) else { return }
        setFrame(frame, display: false)
        let size = WindowLayout.expandedContentSize(display: display)
        backgroundView.frame = CGRect(origin: .zero, size: size)
        closeButton?.frame = CGRect(x: 12, y: size.height - 26, width: 14, height: 14)
        closeButton?.isHidden = false
        for item in itemViews {
            item.frame = WindowLayout.expandedFrame(for: item.index, display: display, windowHeight: size.height)
        }
        let focus = itemViews.first(where: { $0.isActive })?.frame
        OverlayShell.installContent(backgroundView, in: self, size: size, focus: focus)
    }

    private func cancelDrag() {
        draggingView?.cancelGesture()
        draggingView = nil
        _ = drag.end()
        if let originalOrder { workspaces = originalOrder }
        originalOrder = nil
    }

    // MARK: - Drag Reorder — delegated to DragCoordinator for state machine

    private func handleDragMove(to point: NSPoint) {
        guard mode == .expanded, let dragging = draggingView, drag.isDragging else { return }

        guard let (_, target) = drag.move(to: point, windowHeight: backgroundView.bounds.height) else { return }

        itemViews.remove(at: dragging.index)
        itemViews.insert(dragging, at: target)
        for (index, view) in itemViews.enumerated() { view.index = index }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            for view in itemViews where view !== dragging {
                view.animator().frame = WindowLayout.expandedFrame(
                    for: view.index, display: display, windowHeight: backgroundView.bounds.height
                )
            }
        }
    }

    private func handleDragEnd() {
        guard let dragging = draggingView else { return }
        let finalIndex = drag.end() ?? dragging.index
        if let originalOrder, originalOrder != workspaces { onOrderChanged?(workspaces) }
        originalOrder = nil
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            dragging.animator().frame = WindowLayout.expandedFrame(
                for: finalIndex, display: display, windowHeight: backgroundView.bounds.height
            )
        }
        draggingView = nil
    }
}
