import AppKit

struct SelectionEvent {
    /// nil → the app doesn't expose its selection; read it with Cmd+C on click.
    let text: String?
    /// Mouse-up location, Cocoa screen coordinates.
    let point: NSPoint
}

/// Watches global mouse events and reports when the user has probably selected text.
final class SelectionWatcher {
    var onSelection: ((SelectionEvent) -> Void)?
    var onMouseDown: (() -> Void)?
    var onKeyDown: ((NSEvent) -> Void)?
    var onScroll: (() -> Void)?

    static let ignoredBundleIDs: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.systemuiserver",
        "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.Spotlight",
        "com.apple.loginwindow", "com.apple.screencaptureui",
    ]

    private let reader: SelectionReader
    private let axQueue: DispatchQueue
    private var monitors: [Any] = []
    private var downPoint = NSPoint.zero
    private var generation = 0
    private var snapshot: SelectionReader.Snapshot?  // only touched on axQueue

    init(reader: SelectionReader, axQueue: DispatchQueue) {
        self.reader = reader
        self.axQueue = axQueue
    }

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        add(.leftMouseDown) { [weak self] e in self?.mouseDown(e) }
        add(.leftMouseUp) { [weak self] e in self?.mouseUp(e) }
        add(.rightMouseDown) { [weak self] _ in self?.generation += 1; self?.onMouseDown?() }
        add(.keyDown) { [weak self] e in self?.keyDown(e) }
        add(.scrollWheel) { [weak self] _ in self?.onScroll?() }
    }

    private func add(_ mask: NSEvent.EventTypeMask, _ handler: @escaping (NSEvent) -> Void) {
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) {
            monitors.append(m)
        }
    }

    private func mouseDown(_ e: NSEvent) {
        generation += 1
        downPoint = NSEvent.mouseLocation
        onMouseDown?()
        let axPoint = Self.axPoint(downPoint)
        axQueue.async { [reader] in
            self.snapshot = reader.snapshot(atAXPoint: axPoint)
        }
    }

    private func mouseUp(_ e: NSEvent) {
        let up = NSEvent.mouseLocation
        let dragged = hypot(up.x - downPoint.x, up.y - downPoint.y) >= 8
        let multiClick = e.clickCount >= 2
        let shiftClick = e.modifierFlags.contains(.shift)
        guard dragged || multiClick || shiftClick else { return }

        let gen = generation
        // Give the app a moment to update its selection.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, gen == self.generation,
                  let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier != getpid(),
                  !Self.ignoredBundleIDs.contains(app.bundleIdentifier ?? "") else { return }
            let pid = app.processIdentifier

            self.axQueue.async { [reader = self.reader] in
                let snap = self.snapshot
                // The window moved or resized → window drag, not a selection.
                if let snap, let window = snap.window, let before = snap.frame,
                   let after = reader.frame(of: window), before != after { return }

                let text: String?
                switch reader.readAX(pid: pid) {
                case .none:
                    return
                case .text(let s):
                    // Same selection as before the click → scrollbar drag, drag-and-drop, …
                    if !multiClick, let snap, snap.pid == pid, snap.selection == s { return }
                    text = s
                case .unknown:
                    text = nil
                }
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.onSelection?(SelectionEvent(text: text, point: up))
                }
            }
        }
    }

    private func keyDown(_ e: NSEvent) {
        // Ignore the Cmd+C we post ourselves.
        if e.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return }
        generation += 1
        onKeyDown?(e)
    }

    /// Cocoa (bottom-left origin) → Accessibility (top-left origin of the main screen).
    static func axPoint(_ p: NSPoint) -> CGPoint {
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return CGPoint(x: p.x, y: mainHeight - p.y)
    }
}
