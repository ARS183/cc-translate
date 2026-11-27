import AppKit

/// Shared setup for our floating, non-activating windows (they never steal focus
/// from the app you're reading in).
func makePanelStyle(size: NSSize) -> (NSRect, NSWindow.StyleMask) {
    (NSRect(origin: .zero, size: size), [.nonactivatingPanel, .borderless])
}

/// Returns the content view to add subviews to.
func configureFloatingPanel(_ panel: NSPanel, size: NSSize, cornerRadius: CGFloat) -> NSView {
    panel.isFloatingPanel = true
    panel.level = .popUpMenu
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false

    let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
    effect.material = .popover
    effect.state = .active
    effect.blendingMode = .behindWindow
    effect.wantsLayer = true
    effect.layer?.cornerRadius = cornerRadius
    effect.layer?.masksToBounds = true
    effect.autoresizingMask = [.width, .height]
    panel.contentView = effect
    return effect
}

/// Keeps a window of `size` fully on the screen that contains `point`.
func clampToScreen(_ origin: NSPoint, size: NSSize, near point: NSPoint) -> NSPoint {
    let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
    guard let visible = screen?.visibleFrame else { return origin }
    var o = origin
    o.x = min(max(o.x, visible.minX + 4), visible.maxX - size.width - 4)
    o.y = min(max(o.y, visible.minY + 4), visible.maxY - size.height - 4)
    return o
}

final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - The small "译" button

final class FloatingButton {
    static let size: CGFloat = 28

    private let panel: NSPanel
    private let view = ButtonView()
    private var hideTimer: Timer?
    private var onClick: (() -> Void)?

    init() {
        let size = NSSize(width: Self.size, height: Self.size)
        let (rect, style) = makePanelStyle(size: size)
        panel = NSPanel(contentRect: rect, styleMask: style, backing: .buffered, defer: true)
        let content = configureFloatingPanel(panel, size: size, cornerRadius: 7)
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        content.addSubview(view)
        view.onClick = { [weak self] in self?.onClick?() }
        view.onHover = { [weak self] inside in
            // Don't vanish while the pointer is on it.
            if inside { self?.hideTimer?.invalidate() } else { self?.scheduleHide(after: 1.5) }
        }
    }

    func show(at point: NSPoint, onClick: @escaping () -> Void) {
        self.onClick = onClick
        let size = NSSize(width: Self.size, height: Self.size)
        let origin = clampToScreen(NSPoint(x: point.x + 6, y: point.y - 6 - Self.size), size: size, near: point)
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        scheduleHide(after: 4)
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        if panel.isVisible { panel.orderOut(nil) }
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.hide()
        }
    }
}

private final class ButtonView: NSView {
    var onClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    private var hovering = false { didSet { needsDisplay = true } }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func mouseEntered(with event: NSEvent) { hovering = true; onHover?(true) }
    override func mouseExited(with event: NSEvent) { hovering = false; onHover?(false) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            NSColor.controlAccentColor.withAlphaComponent(0.3).setFill()
            bounds.fill()
        }
        let label = NSAttributedString(string: "译", attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
        ])
        let s = label.size()
        label.draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2))
    }
}
