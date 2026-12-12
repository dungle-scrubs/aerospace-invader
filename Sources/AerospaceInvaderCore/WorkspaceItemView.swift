import Cocoa

/// A single workspace item rendered as a compact pill or expanded tile.
/// Handles click and drag interactions; delegates actions via closures.
public final class WorkspaceItemView: NSView {
    /// The workspace name this view represents.
    public let workspace: String

    /// Current position index within the parent's ordered list (mutated during drag reorder).
    public var index: Int

    /// Whether this workspace is the currently focused one.
    public var isActive: Bool = false {
        didSet { updateAppearance() }
    }

    /// Whether the view is rendered in expanded tile mode vs compact pill mode.
    public var isExpanded: Bool = false

    /// Called when the user clicks (or taps-without-dragging) this workspace.
    public var onClick: ((String) -> Void)?
    /// Called when a drag gesture begins.
    public var onDragStart: (() -> Void)?
    /// Called continuously as the view is dragged, with the midpoint in superview coords.
    public var onDragMove: ((NSPoint) -> Void)?
    /// Called when the drag gesture ends.
    public var onDragEnd: (() -> Void)?

    private lazy var label: NSTextField = {
        let lbl = NSTextField(labelWithString: workspace)
        lbl.font = Style.font
        lbl.alignment = .center
        lbl.translatesAutoresizingMaskIntoConstraints = false
        return lbl
    }()

    private var isDragging = false
    private var exceededThreshold = false
    private var dragOffset: NSPoint = .zero
    private var mouseDownLocation: NSPoint = .zero

    /// Creates a workspace item view.
    /// - Parameters:
    ///   - workspace: The workspace name to display.
    ///   - index: The initial position index.
    public init(workspace: String, index: Int) {
        self.workspace = workspace
        self.index = index
        super.init(frame: .zero)
        setupView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("WorkspaceItemView is programmatic-only") }

    private func setupView() {
        wantsLayer = true
        layer?.cornerRadius = 4

        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toolTip = workspace
        addSubview(label)
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -8),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        updateAppearance()
    }

    /// Updates colors, corner radius, and font based on `isActive` and `isExpanded` state.
    public func updateAppearance() {
        if isExpanded {
            layer?.cornerRadius = 10
            if isActive {
                layer?.backgroundColor = Style.tileActiveColor.cgColor
                layer?.borderColor = Style.activeColor.cgColor
                layer?.borderWidth = 2
            } else {
                layer?.backgroundColor = Style.tileInactiveColor.cgColor
                layer?.borderWidth = 0
            }
            label.textColor = .white
            label.font = NSFont.monospacedSystemFont(ofSize: 18, weight: .semibold)
        } else {
            layer?.cornerRadius = 4
            if isActive {
                layer?.backgroundColor = Style.activeHighlightColor.cgColor
                layer?.borderColor = Style.borderColor.cgColor
                layer?.borderWidth = 1
                label.textColor = Style.activeColor
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
                layer?.borderWidth = 0
                label.textColor = Style.inactiveColor
            }
            label.font = Style.font
        }
    }

    // MARK: - Mouse Events

    public override func mouseDown(with event: NSEvent) {
        guard isExpanded else { return }

        exceededThreshold = false
        isDragging = true
        let loc = convert(event.locationInWindow, from: nil)
        dragOffset = NSPoint(x: loc.x, y: loc.y)
        mouseDownLocation = superview?.convert(event.locationInWindow, from: nil) ?? .zero
        superview?.addSubview(self)
        onDragStart?()

        NSCursor.closedHand.push()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.1
            self.animator().alphaValue = 0.85
            self.layer?.shadowColor = NSColor.black.cgColor
            self.layer?.shadowOpacity = 0.5
            self.layer?.shadowRadius = 12
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        guard isDragging, isExpanded, let sv = superview else { return }
        _ = sv.autoscroll(with: event)
        let loc = sv.convert(event.locationInWindow, from: nil)
        exceededThreshold = exceededThreshold || distance(to: loc) >= 5
        guard exceededThreshold else { return }
        frame.origin = NSPoint(x: loc.x - dragOffset.x, y: loc.y - dragOffset.y)
        onDragMove?(NSPoint(x: frame.midX, y: frame.midY))
    }

    private func distance(to point: CGPoint) -> CGFloat {
        hypot(point.x - mouseDownLocation.x, point.y - mouseDownLocation.y)
    }

    func cancelGesture() {
        guard isDragging else { return }
        isDragging = false
        NSCursor.pop()
        alphaValue = 1
        layer?.shadowOpacity = 0
    }

    public override func mouseUp(with event: NSEvent) {
        guard isDragging, let parent = superview else { return }
        let loc = parent.convert(event.locationInWindow, from: nil)
        let clicked = isExpanded && !exceededThreshold && distance(to: loc) < 5
        cancelGesture()
        onDragEnd?()
        if clicked { onClick?(workspace) }
    }

    public override var mouseDownCanMoveWindow: Bool { false }
}
