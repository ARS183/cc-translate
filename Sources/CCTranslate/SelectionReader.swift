import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum AXSelection: Equatable {
    case text(String)
    /// The app told us nothing is selected.
    case none
    /// The app doesn't expose its selection; fall back to Cmd+C.
    case unknown
}

/// Reads the selected text of other apps.
/// All AX methods must be called on one serial queue (see AppDelegate.axQueue).
final class SelectionReader {
    struct Snapshot {
        let pid: pid_t
        let selection: String?
        let window: AXUIElement?
        let frame: CGRect?
    }

    private let systemWide = AXUIElementCreateSystemWide()
    private var manualAXEnabled = Set<pid_t>()

    init() {
        // Never let a hung app block us for long.
        AXUIElementSetMessagingTimeout(systemWide, 0.3)
    }

    // MARK: Accessibility

    func readAX(pid: pid_t) -> AXSelection {
        let app = AXUIElementCreateApplication(pid)
        enableManualAccessibility(app, pid: pid)

        guard let focused = element(app, kAXFocusedUIElementAttribute) else { return .unknown }
        if string(focused, kAXSubroleAttribute) == kAXSecureTextFieldSubrole { return .none }

        // 1. Native text views, text fields, most Electron/Chromium content.
        var plainWasEmpty = false
        if let s = string(focused, kAXSelectedTextAttribute) {
            if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .text(s) }
            plainWasEmpty = true
        }

        // 2. Web content (Safari, Mail, Chrome): text-marker selection on the element
        //    or an ancestor web area.
        var current: AXUIElement? = focused
        for _ in 0..<8 {
            guard let el = current else { break }
            if let s = markerSelectedText(el) {
                return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .none : .text(s)
            }
            current = element(el, kAXParentAttribute)
        }

        if plainWasEmpty, let role = string(focused, kAXRoleAttribute),
           ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) {
            return .none
        }
        return .unknown
    }

    /// Taken at mouse-down: which window is under the cursor and what was selected,
    /// so mouse-up can tell a real new selection from a window drag or scrollbar drag.
    func snapshot(atAXPoint p: CGPoint) -> Snapshot? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(p.x), Float(p.y), &hit) == .success,
              let hit else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(hit, &pid)
        let window = element(hit, kAXWindowAttribute)
            ?? (string(hit, kAXRoleAttribute) == kAXWindowRole ? hit : nil)
        var selection: String?
        if case .text(let s) = readAX(pid: pid) { selection = s }
        return Snapshot(pid: pid, selection: selection, window: window, frame: window.flatMap(frame(of:)))
    }

    func frame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    /// Electron apps (Claude desktop, Slack, VS Code) only build their accessibility
    /// tree when asked. Harmless for other apps.
    private func enableManualAccessibility(_ app: AXUIElement, pid: pid_t) {
        guard !manualAXEnabled.contains(pid) else { return }
        manualAXEnabled.insert(pid)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private func markerSelectedText(_ el: AXUIElement) -> String? {
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, "AXSelectedTextMarkerRange" as CFString, &range) == .success,
              let range else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
                el, "AXStringForTextMarkerRange" as CFString, range, &value) == .success else { return nil }
        return (value as? String) ?? ""
    }

    private func element(_ el: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func string(_ el: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    // MARK: Cmd+C fallback

    /// Sends Cmd+C to the frontmost app, reads the copied text, then restores the
    /// clipboard exactly as it was. Returns nil if nothing got copied.
    @MainActor
    func readViaCopy() async -> String? {
        let pb = NSPasteboard.general
        let saved: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { dict[type] = data }
            }
            return dict
        }
        let before = pb.changeCount
        postCommandC()

        var changed = false
        for _ in 0..<25 {  // up to 250 ms
            try? await Task.sleep(nanoseconds: 10_000_000)
            if pb.changeCount != before { changed = true; break }
        }
        guard changed else { return nil }
        try? await Task.sleep(nanoseconds: 20_000_000)  // let the app finish writing all types

        let text = pb.string(forType: .string)
        pb.clearContents()
        if !saved.isEmpty {
            pb.writeObjects(saved.map { dict in
                let item = NSPasteboardItem()
                for (type, data) in dict { item.setData(data, forType: type) }
                return item
            })
        }
        return text
    }

    private func postCommandC() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyC = CGKeyCode(kVK_ANSI_C)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyC, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyC, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
