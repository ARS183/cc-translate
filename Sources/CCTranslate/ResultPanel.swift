import AppKit
import CCTranslateCore

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }  // Esc while focused
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// The popup that shows the translation.
final class ResultPanel {
    private static let width: CGFloat = 420
    private static let pad: CGFloat = 14
    private static let maxTextHeight: CGFloat = 360

    private let panel: KeyablePanel
    private let content = FlippedView()
    private let originalLabel = NSTextField(wrappingLabelWithString: "")
    private let scrollView = NSScrollView()
    private let textView = NSTextView()
    private let languageLabel = NSTextField(labelWithString: "")
    private let copyButton = FirstMouseButton(title: "Copy", target: nil, action: nil)
    private let closeButton = FirstMouseButton(title: "", target: nil, action: nil)
    private var anchor = NSPoint.zero
    private var translation = ""

    var isVisible: Bool { panel.isVisible }

    init() {
        let size = NSSize(width: Self.width, height: 120)
        let (rect, style) = makePanelStyle(size: size)
        panel = KeyablePanel(contentRect: rect, styleMask: style, backing: .buffered, defer: true)
        let effect = configureFloatingPanel(panel, size: size, cornerRadius: 10)
        panel.becomesKeyOnlyIfNeeded = true
        content.frame = effect.bounds
        content.autoresizingMask = [.width, .height]
        effect.addSubview(content)

        originalLabel.font = .systemFont(ofSize: 12)
        originalLabel.textColor = .secondaryLabelColor
        originalLabel.maximumNumberOfLines = 2
        originalLabel.lineBreakMode = .byTruncatingTail
        originalLabel.cell?.truncatesLastVisibleLine = true

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 15)
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]

        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        languageLabel.font = .systemFont(ofSize: 11)
        languageLabel.textColor = .tertiaryLabelColor
        languageLabel.lineBreakMode = .byTruncatingTail

        copyButton.bezelStyle = .rounded
        copyButton.controlSize = .small
        copyButton.font = .systemFont(ofSize: 11)
        copyButton.target = self
        copyButton.action = #selector(copyTranslation)

        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(close)

        [originalLabel, scrollView, languageLabel, copyButton, closeButton].forEach(content.addSubview)
    }

    // MARK: States

    func showLoading(original: String, at point: NSPoint) {
        anchor = point
        translation = ""
        setOriginal(original)
        setBody("Translating…", color: .secondaryLabelColor)
        languageLabel.stringValue = ""
        copyButton.isHidden = true
        layoutAndShow()
    }

    func showResult(_ t: TranslationResult) {
        applyResult(t)
        layoutAndShow()
    }

    /// For the README image: lays out a finished translation and hands back the
    /// popup's content view without showing a window.
    func renderableContent(for t: TranslationResult) -> NSView {
        setOriginal(t.original)
        applyResult(t)
        let size = layoutContent()
        content.removeFromSuperview()
        content.autoresizingMask = []
        content.frame = NSRect(origin: .zero, size: size)
        return content
    }

    private func applyResult(_ t: TranslationResult) {
        translation = t.text
        setBody(t.text, color: .labelColor)
        var label = "\(TextPrep.languageName(t.sourceLanguage)) → \(TextPrep.languageName(t.targetLanguage))  ·  \(t.engine.displayName)"
        if let note = t.note { label += "  ·  \(note)" }
        languageLabel.stringValue = label
        languageLabel.toolTip = label
        copyButton.title = "Copy"
        copyButton.isHidden = false
    }

    func showError(_ message: String) {
        setBody(message, color: .systemRed)
        copyButton.isHidden = true
        layoutAndShow()
    }

    /// A message with no original text (hotkey with nothing selected, missing permission).
    func showMessage(_ message: String, at point: NSPoint) {
        anchor = point
        translation = ""
        setOriginal("")
        setBody(message, color: .secondaryLabelColor)
        languageLabel.stringValue = ""
        copyButton.isHidden = true
        layoutAndShow()
    }

    @objc func close() {
        if panel.isVisible { panel.orderOut(nil) }
    }

    @objc private func copyTranslation() {
        guard !translation.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(translation, forType: .string)
        copyButton.title = "Copied ✓"
    }

    // MARK: Layout

    private func setOriginal(_ s: String) {
        originalLabel.stringValue = s.replacingOccurrences(of: "\n", with: " ")
        originalLabel.isHidden = s.isEmpty
    }

    private func setBody(_ s: String, color: NSColor) {
        textView.string = s
        textView.textColor = color
        textView.font = .systemFont(ofSize: 15)
    }

    private func layoutAndShow() {
        let size = layoutContent()
        // Prefer just below the cursor; flip above if there's no room.
        var origin = NSPoint(x: anchor.x + 6, y: anchor.y - 8 - size.height)
        if let visible = (NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) } ?? NSScreen.main)?.visibleFrame,
           origin.y < visible.minY + 4 {
            origin.y = anchor.y + 12
        }
        origin = clampToScreen(origin, size: size, near: anchor)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }

    /// Positions the subviews and returns the popup size.
    private func layoutContent() -> NSSize {
        let pad = Self.pad, width = Self.width, inner = width - pad * 2
        var y: CGFloat = 12

        if !originalLabel.isHidden {
            originalLabel.preferredMaxLayoutWidth = inner
            let h = originalLabel.sizeThatFits(NSSize(width: inner, height: 100)).height
            originalLabel.frame = NSRect(x: pad, y: y, width: inner, height: h)
            y += h + 8
        }

        // Measure the translation text at the panel's width.
        textView.frame = NSRect(x: 0, y: 0, width: inner, height: 10)
        textView.textContainer?.containerSize = NSSize(width: inner, height: .greatestFiniteMagnitude)
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let used = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 20
        let textHeight = min(max(ceil(used), 20), Self.maxTextHeight)
        textView.frame.size.height = max(ceil(used), textHeight)
        scrollView.frame = NSRect(x: pad, y: y, width: inner, height: textHeight)
        y += textHeight + 10

        languageLabel.sizeToFit()
        languageLabel.frame = NSRect(x: pad, y: y + 3, width: inner - 110, height: languageLabel.frame.height)
        closeButton.frame = NSRect(x: width - pad - 16, y: y + 3, width: 16, height: 16)
        copyButton.sizeToFit()
        copyButton.frame.origin = NSPoint(x: closeButton.frame.minX - 8 - copyButton.frame.width, y: y)
        y += 22 + 10

        return NSSize(width: width, height: y)
    }
}
