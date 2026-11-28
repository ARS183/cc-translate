import AppKit
import CCTranslateCore

/// Draws the README image: a document with a selected sentence and the real
/// translation popup (same view code as the app, live on-device translation).
/// Run with `CCTranslate --render-screenshot docs/screenshot.png`.
@MainActor
enum ScreenshotRenderer {
    static let selected = "Reading in a second language is slow, not because the ideas are hard, but because every unfamiliar phrase pulls you out of the text."
    static let rest = " That is why this app exists."

    static func render(to path: String) async throws {
        let result = try await Translator.shared.translate(selected)
        let width: CGFloat = 760, margin: CGFloat = 32

        let canvas = Canvas(frame: NSRect(x: 0, y: 0, width: width, height: 400))
        canvas.appearance = NSAppearance(named: .aqua)

        // The "document": a window card with the paragraph, first sentence selected.
        let card = NSRect(x: margin, y: margin, width: width - margin * 2, height: 0)
        let text = NSTextView(frame: NSRect(x: card.minX + 28, y: card.minY + 48,
                                            width: card.width - 56, height: 10))
        text.drawsBackground = false
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        let attributed = NSMutableAttributedString(string: selected + rest, attributes: [
            .font: NSFont.systemFont(ofSize: 17),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ])
        attributed.addAttribute(.backgroundColor, value: NSColor.selectedTextBackgroundColor,
                                range: NSRange(location: 0, length: (selected as NSString).length))
        text.textStorage?.setAttributedString(attributed)
        let layout = text.layoutManager!, container = text.textContainer!
        layout.ensureLayout(for: container)
        text.frame.size.height = ceil(layout.usedRect(for: container).height)
        canvas.addSubview(text)

        // Mouse-up point = end of the selection, where the app opens the popup.
        let lastGlyph = layout.glyphIndexForCharacter(at: (selected as NSString).length - 1)
        let endRect = layout.boundingRect(forGlyphRange: NSRange(location: lastGlyph, length: 1), in: container)
        let anchor = NSPoint(x: text.frame.minX + endRect.maxX, y: text.frame.minY + endRect.maxY)

        let popup = ResultPanel().renderableContent(for: result)
        let x = min(anchor.x + 6, card.maxX - popup.frame.width - 20)
        popup.frame.origin = NSPoint(x: x, y: anchor.y + 10)
        canvas.addSubview(popup)

        canvas.card = NSRect(x: card.minX, y: card.minY, width: card.width,
                             height: popup.frame.maxY + 36 - card.minY)
        canvas.popup = popup.frame
        canvas.setFrameSize(NSSize(width: width, height: canvas.card.maxY + margin))

        // Render at 2x for Retina.
        let size = canvas.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        canvas.appearance?.performAsCurrentDrawingAppearance {
            canvas.cacheDisplay(in: canvas.bounds, to: rep)
        }
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Backdrop, document window and popup background (the real popup uses
/// frosted glass, which can't be drawn offscreen, so it gets a solid fill).
private final class Canvas: NSView {
    var card = NSRect.zero
    var popup = NSRect.zero
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: NSColor(srgbRed: 0.80, green: 0.86, blue: 0.95, alpha: 1),
                   ending: NSColor(srgbRed: 0.91, green: 0.86, blue: 0.95, alpha: 1))?
            .draw(in: bounds, angle: 0)

        drawRounded(card, radius: 12, fill: .white, shadowBlur: 24, shadowAlpha: 0.18)
        // Title bar dots.
        for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: card.minX + 16 + CGFloat(i) * 20, y: card.minY + 14,
                                        width: 12, height: 12)).fill()
        }
        drawRounded(popup, radius: 10, fill: NSColor(srgbRed: 0.965, green: 0.965, blue: 0.975, alpha: 1),
                    shadowBlur: 20, shadowAlpha: 0.28)
    }

    private func drawRounded(_ rect: NSRect, radius: CGFloat, fill: NSColor,
                             shadowBlur: CGFloat, shadowAlpha: CGFloat) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = shadowBlur
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.shadowColor = NSColor.black.withAlphaComponent(shadowAlpha)
        shadow.set()
        fill.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.10).setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }
}
