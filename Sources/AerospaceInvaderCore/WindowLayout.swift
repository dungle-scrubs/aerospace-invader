import Cocoa
import CoreGraphics

/// Deep layout module that owns every frame for the workspace OSD — compact pill bar and
/// expanded grid — without holding an `NSWindow` or `NSScreen`. Previously `WorkspaceWindow`
/// computed `windowFrame` + `backgroundView.frame` + each `item.frame` inline with duplicated
/// `NSAnimationContext` blocks and `NSScreen.main!.visibleFrame` captured inside the layout.
/// Now the math is pure: callers pass `visibleFrame` in, get frames out, and the panel only
/// applies them. That is the depth — one place for every rect, testable without AppKit.
public enum WindowLayout {
    // MARK: - Compact

    /// Window frame for the compact pill bar, centered at the top of `visibleFrame`.
    public static func compactWindowFrame(display: WorkspaceDisplay, in visibleFrame: CGRect) -> CGRect {
        display.compactLayout.windowFrame(in: visibleFrame)
    }

    /// Size of the compact window content (background view) — mirrors `CompactLayout` height.
    public static func compactContentSize(display: WorkspaceDisplay) -> CGSize {
        let c = display.compactLayout
        return CGSize(width: c.totalWidth, height: c.windowHeight)
    }

    /// Pill widths for the compact bar — one source, not recomputed in the panel.
    public static func compactPillWidths(display: WorkspaceDisplay) -> [CGFloat] {
        display.compactLayout.pillWidths
    }

    public static func compactItemFrames(display: WorkspaceDisplay) -> [CGRect] {
        display.compactLayout.itemFrames()
    }

    /// Keep the active pill and its nearest neighbors visible without splitting a pill.
    static func compactFrames(display: WorkspaceDisplay, width: CGFloat) -> [Int: CGRect] {
        let layout = display.compactLayout
        let frames = layout.itemFrames()
        guard !frames.isEmpty else { return [:] }
        let active = display.focused.flatMap { display.workspaces.firstIndex(of: $0) } ?? 0
        let space = max(0, width - 2 * layout.outerPadding)
        var first = active
        var last = active
        while first > 0 || last < frames.count - 1 {
            let left = first > 0 && frames[last].maxX - frames[first - 1].minX <= space
            let right = last + 1 < frames.count && frames[last + 1].maxX - frames[first].minX <= space
            if left && (!right || active - first <= last - active) {
                first -= 1
            } else if right {
                last += 1
            } else {
                break
            }
        }
        let span = min(space, frames[last].maxX - frames[first].minX)
        let offset = (width - span) / 2 - frames[first].minX
        var visible: [Int: CGRect] = [:]
        for index in first...last {
            var frame = frames[index].offsetBy(dx: offset, dy: 0)
            frame.size.width = min(frame.width, space)
            visible[index] = frame
        }
        return visible
    }

    // MARK: - Expanded

    /// Window frame for the expanded grid, centered in `visibleFrame`.
    /// Mirrors `WorkspaceWindow.layoutExpanded`'s `midX - width/2` centering.
    public static func expandedWindowFrame(display: WorkspaceDisplay, in visibleFrame: CGRect) -> CGRect? {
        guard !display.state.workspaces.isEmpty else { return nil }
        let size = display.expandedGrid.contentSize
        let content = CGSize(width: min(size.width, visibleFrame.width), height: min(size.height, visibleFrame.height))
        let x = visibleFrame.midX - content.width / 2
        let y = visibleFrame.midY - content.height / 2
        return CGRect(x: x, y: y, width: content.width, height: content.height)
    }

    /// Content size for the expanded grid (background view = window).
    public static func expandedContentSize(display: WorkspaceDisplay) -> CGSize {
        display.expandedGrid.contentSize
    }

    /// Frame for the item at `index` inside an expanded window of `windowHeight`.
    public static func expandedFrame(
        for index: Int,
        display: WorkspaceDisplay,
        windowHeight: CGFloat
    ) -> CGRect {
        display.expandedGrid.frame(forIndex: index, windowHeight: windowHeight)
    }

    /// Index nearest to `point` inside an expanded window of the given `windowHeight`.
    public static func expandedIndex(for point: CGPoint, display: WorkspaceDisplay, windowHeight: CGFloat) -> Int {
        display.expandedGrid.index(forPoint: point, windowHeight: windowHeight)
    }
}
