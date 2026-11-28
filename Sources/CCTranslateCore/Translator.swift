import Foundation

// MARK: - Model

public struct TranslationResult: Equatable, Sendable {
    public let original: String
    public let text: String
    /// Detected input language, e.g. "en", "zh-Hans".
    public let sourceLanguage: String?
    /// "en" or "zh-CN".
    public let targetLanguage: String
}

public enum TranslatorError: LocalizedError, Equatable {
    case emptyInput
    case languagePackMissing
    case unsupportedLanguage
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "No text selected."
        case .languagePackMissing:
            return "This language isn't downloaded yet. Add it in System Settings → General → Language & Region → Translation Languages."
        case .unsupportedLanguage: return "Apple's translator doesn't support this language pair."
        case .failed(let message): return "Translation failed: \(message)"
        }
    }
}

// MARK: - Text preparation

public enum TextPrep {
    public static let maxLength = 5000

    /// Chinese text → "en"; everything else → "zh-CN".
    /// Counts Han characters against Latin *words*, so Chinese sentences with a few
    /// English terms ("我用Python写script") still count as Chinese.
    public static func targetLanguage(for text: String) -> String {
        var han = 0, kana = 0, latinWords = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isLatin = (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || (0xC0...0x24F).contains(v)
            if isLatin {
                if !inWord { latinWords += 1; inWord = true }
            } else {
                inWord = false
            }
            switch v {
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2EBEF: han += 1
            case 0x3040...0x30FF: kana += 1
            default: break
            }
        }
        if kana > 0 { return "zh-CN" }  // Japanese → Chinese
        return (han > 0 && han >= latinWords) ? "en" : "zh-CN"
    }

    /// Trims, joins lines soft-wrapped by PDFs ("that\ncontinues" → "that continues"),
    /// keeps paragraph breaks and lists, and caps the length.
    public static func normalize(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "\r\n", with: "\n")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(
            of: "(?<!\\n)[ \\t]*\\n[ \\t]*(?=[a-z])", with: " ", options: .regularExpression)
        if t.count > maxLength { t = String(t.prefix(maxLength)) }
        return t
    }

    public static func languageName(_ code: String?) -> String {
        guard let code else { return "?" }
        if code.hasPrefix("zh") { return "中文" }
        switch code {
        case "en": return "English"
        case "ja": return "日本語"
        case "ko": return "한국어"
        case "fr": return "Français"
        case "de": return "Deutsch"
        case "es": return "Español"
        case "ru": return "Русский"
        default: return code.uppercased()
        }
    }
}

// MARK: - Translator

/// Translates with Apple's on-device engine (the one Safari uses): free, offline,
/// and the text never leaves the Mac.
@MainActor
public final class Translator {
    public static let shared = Translator()

    private let sessions = AppleSessions()
    private var cache: [String: TranslationResult] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 50

    public init() {}

    /// Loads both directions right away, so the first real translation after launch
    /// takes about as long as later ones (~0.65 s instead of 1–2 s).
    public func warmUp() {
        sessions.warmUp(from: "en", to: AppleEngine.language(forTarget: "zh-CN"), sample: "Hello.")
        sessions.warmUp(from: "zh-Hans", to: AppleEngine.language(forTarget: "en"), sample: "你好。")
    }

    public func translate(_ raw: String) async throws -> TranslationResult {
        let text = TextPrep.normalize(raw)
        guard !text.isEmpty else { throw TranslatorError.emptyInput }
        var target = TextPrep.targetLanguage(for: text)
        let source = AppleEngine.detectSource(text, target: target)
        // The heuristic guessed the input's own language (e.g. "I love 中国" judged
        // Chinese but detected as English): flip the direction.
        if source.prefix(2) == target.prefix(2) { target = target == "en" ? "zh-CN" : "en" }

        let key = target + "\u{1}" + text
        if let hit = cache[key] { return hit }
        let out = try await sessions.translate(text, from: source, to: AppleEngine.language(forTarget: target))
        let result = TranslationResult(original: text, text: out, sourceLanguage: source, targetLanguage: target)
        cache[key] = result
        cacheOrder.append(key)
        if cacheOrder.count > cacheLimit { cache.removeValue(forKey: cacheOrder.removeFirst()) }
        return result
    }
}
