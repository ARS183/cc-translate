import Foundation

// MARK: - Model

public enum Engine: String, CaseIterable, Sendable {
    case google, deepl, apple

    public var displayName: String {
        switch self {
        case .google: return "Google"
        case .deepl: return "DeepL"
        case .apple: return "Apple"
        }
    }

    /// Engines to try, in order, when this one is chosen. Apple is the last resort
    /// because it is offline and never rate-limited.
    public var fallbackChain: [Engine] {
        switch self {
        case .google: return [.google, .apple]
        case .deepl: return [.deepl, .google, .apple]
        case .apple: return [.apple, .google]
        }
    }
}

public struct TranslationResult: Equatable, Sendable {
    public let original: String
    public let text: String
    /// Language the engine detected for the input, e.g. "en", "zh-CN".
    public let sourceLanguage: String?
    public let targetLanguage: String
    /// The engine that produced `text`.
    public var engine: Engine = .google
    /// Set when the chosen engine failed and another one answered, e.g. "Google 429".
    public var note: String? = nil
}

public enum TranslatorError: LocalizedError, Equatable {
    case emptyInput
    case http(Int)          // Google
    case badResponse        // Google
    case network(String)
    case deepLHTTP(Int)
    case deepLBadResponse
    case deepLKeyMissing
    case googlePaused
    case appleNotInstalled
    case appleUnsupported
    case appleFailed(String)
    case appleNeedsNewerMacOS

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "No text selected."
        case .http(429): return "Google returned 429 (too many requests). Try again in a minute."
        case .http(let code): return "Google returned HTTP \(code)."
        case .badResponse: return "Couldn't read Google's response."
        case .network(let message): return message
        case .deepLHTTP(403): return "DeepL rejected the API key (HTTP 403)."
        case .deepLHTTP(456): return "DeepL's monthly character quota is used up (HTTP 456)."
        case .deepLHTTP(429): return "DeepL: too many requests (HTTP 429). Try again shortly."
        case .deepLHTTP(let code): return "DeepL returned HTTP \(code)."
        case .deepLBadResponse: return "Couldn't read DeepL's response."
        case .deepLKeyMissing: return "No DeepL API key set. Menu bar icon → DeepL API Key…"
        case .googlePaused: return "Google is rate-limiting this Mac (HTTP 429), so it's paused for 10 minutes."
        case .appleNotInstalled:
            return "Apple's translator needs this language pack. Add it in System Settings → General → Language & Region → Translation Languages."
        case .appleUnsupported: return "Apple's translator doesn't support this language pair."
        case .appleFailed(let message): return "Apple's translator failed: \(message)"
        case .appleNeedsNewerMacOS: return "Apple's translator needs macOS 26 or later."
        }
    }

    /// Short reason shown in the popup when `engine` failed and the next one answered.
    public static func note(for engine: Engine, error: Error) -> String {
        if engine == .deepl { return DeepL.fallbackNote(for: error) }
        switch (engine, error as? TranslatorError) {
        case (.google, .googlePaused?): return "Google paused after 429"
        case (.google, .http(let code)?): return "Google \(code)"
        case (.google, .network?): return "Google unreachable"
        case (.google, _): return "Google failed"
        case (.apple, .appleNotInstalled?): return "Apple language pack missing"
        case (.apple, .appleUnsupported?): return "Apple can't do this language"
        default: return "\(engine.displayName) failed"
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

    /// application/x-www-form-urlencoded value encoding (ASCII-only allowed set).
    public static func formEncode(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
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

// MARK: - Google response

public enum GoogleResponse {
    /// Parses `translate_a/single?dt=t` output: `[[["译文","原文",...],...], null, "en", ...]`.
    public static func parse(_ data: Data) throws -> (text: String, source: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw TranslatorError.badResponse
        }
        var out = ""
        for segment in segments {
            if let parts = segment as? [Any], let piece = parts.first as? String {
                out += piece
            }
        }
        guard !out.isEmpty else { throw TranslatorError.badResponse }
        let source = root.count > 2 ? root[2] as? String : nil
        return (out, source)
    }
}

// MARK: - Translator

@MainActor
public final class Translator {
    public static let shared = Translator()

    /// Which engine to ask first. DeepL falls back to Google when it fails.
    public var engine: Engine = .google
    /// Supplies the DeepL API key when needed (the app reads it from the Keychain).
    public var deepLKeyProvider: () -> String? = { nil }

    private var session: URLSession
    private var appleSessions: AnyObject?  // AppleSessions (macOS 26+)
    /// After Google answers 429, leave it alone for a while instead of hammering it.
    private var googlePausedUntil = Date.distantPast
    private static let googlePause: TimeInterval = 600
    private var cache: [String: TranslationResult] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 50
    private var lastNetworkUse = Date.distantPast

    public init() {
        session = Self.makeSession()
    }

    /// Ephemeral, so nothing is remembered on disk — in particular not Google's
    /// "supports HTTP/3" (alt-svc) hint. On some networks Google answers HTTP/3
    /// requests with 429 while normal HTTPS works, and a session that has learned
    /// the hint switches to HTTP/3 for every new connection.
    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }

    /// Starts over with a fresh session (and so a fresh HTTPS connection).
    private func replaceSession() {
        session.finishTasksAndInvalidate()
        session = Self.makeSession()
    }

    /// Idle connections get closed; reconnecting in the same session could pick
    /// HTTP/3, so use a fresh session after a pause instead.
    private func refreshSessionIfIdle() {
        if Date().timeIntervalSince(lastNetworkUse) > 30 { replaceSession() }
    }

    public func translate(_ raw: String) async throws -> TranslationResult {
        let text = TextPrep.normalize(raw)
        guard !text.isEmpty else { throw TranslatorError.emptyInput }
        // Try the chosen engine, then the fallbacks; say in the popup why a fallback answered.
        var notes: [String] = []
        var firstError: Error?
        for candidate in engine.fallbackChain {
            do {
                var result = try await translate(text, with: candidate)
                if !notes.isEmpty { result.note = notes.joined(separator: " · ") }
                return result
            } catch {
                if firstError == nil { firstError = error }
                notes.append(TranslatorError.note(for: candidate, error: error))
            }
        }
        throw firstError ?? TranslatorError.badResponse
    }

    /// Checks a DeepL key and returns this month's usage.
    public func deepLUsage(key: String) async throws -> DeepL.Usage {
        let (data, response) = try await send(DeepL.usageRequest(key: key), service: "DeepL")
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw TranslatorError.deepLHTTP(http.statusCode)
        }
        return try DeepL.parseUsage(data)
    }

    /// Opens the TLS connection ahead of time so the first translation is fast.
    public func warmUp() {
        guard Date().timeIntervalSince(lastNetworkUse) > 30 else { return }
        replaceSession()
        lastNetworkUse = Date()
        var url = URL(string: "https://translate.googleapis.com/")!
        if engine == .deepl, let key = deepLKeyProvider(), !key.isEmpty {
            url = DeepL.baseURL(forKey: key)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        session.dataTask(with: req).resume()
    }

    private func translate(_ text: String, with engine: Engine) async throws -> TranslationResult {
        let target = TextPrep.targetLanguage(for: text)
        var result = try await cachedOrFetch(text, target: target, engine: engine)
        // Heuristic guessed the input's own language (e.g. "I love 中国" judged Chinese
        // but the engine says English): flip direction once.
        if let src = result.sourceLanguage, src.prefix(2) == result.targetLanguage.prefix(2) {
            result = try await cachedOrFetch(text, target: target == "en" ? "zh-CN" : "en", engine: engine)
        }
        return result
    }

    private func cachedOrFetch(_ text: String, target: String, engine: Engine) async throws -> TranslationResult {
        let key = engine.rawValue + "\u{1}" + target + "\u{1}" + text
        if let hit = cache[key] { return hit }
        let result: TranslationResult
        switch engine {
        case .google: result = try await fetchGoogle(text, target: target)
        case .deepl: result = try await fetchDeepL(text, target: target)
        case .apple: result = try await fetchApple(text, target: target)
        }
        cache[key] = result
        cacheOrder.append(key)
        if cacheOrder.count > cacheLimit { cache.removeValue(forKey: cacheOrder.removeFirst()) }
        return result
    }

    private func fetchApple(_ text: String, target: String) async throws -> TranslationResult {
        guard #available(macOS 26.0, *) else { throw TranslatorError.appleNeedsNewerMacOS }
        let sessions = (appleSessions as? AppleSessions) ?? AppleSessions()
        appleSessions = sessions
        let source = AppleEngine.detectSource(text, target: target)
        // Apple needs the real source language, so fix the direction before translating.
        let effectiveTarget = source.prefix(2) == target.prefix(2) ? (target == "en" ? "zh-CN" : "en") : target
        let out = try await sessions.translate(text, from: source, to: AppleEngine.language(forTarget: effectiveTarget))
        return TranslationResult(original: text, text: out, sourceLanguage: source,
                                 targetLanguage: effectiveTarget, engine: .apple)
    }

    private func fetchDeepL(_ text: String, target: String) async throws -> TranslationResult {
        guard let key = deepLKeyProvider(), !key.isEmpty else { throw TranslatorError.deepLKeyMissing }
        refreshSessionIfIdle()
        lastNetworkUse = Date()
        let (data, response) = try await send(DeepL.translateRequest(text: text, target: target, key: key),
                                              service: "DeepL")
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw TranslatorError.deepLHTTP(http.statusCode)
        }
        let parsed = try DeepL.parseTranslation(data)
        return TranslationResult(original: text, text: parsed.text, sourceLanguage: parsed.source,
                                 targetLanguage: target, engine: .deepl)
    }

    private func fetchGoogle(_ text: String, target: String) async throws -> TranslationResult {
        guard Date() >= googlePausedUntil else { throw TranslatorError.googlePaused }
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
        ]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded;charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(("q=" + TextPrep.formEncode(text)).utf8)

        refreshSessionIfIdle()
        lastNetworkUse = Date()
        var (data, response) = try await send(req, service: "Google")
        if (response as? HTTPURLResponse)?.statusCode == 429 {
            // Most likely the HTTP/3 path; retry once on a brand-new connection.
            replaceSession()
            (data, response) = try await send(req, service: "Google")
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            if http.statusCode == 429 { googlePausedUntil = Date().addingTimeInterval(Self.googlePause) }
            throw TranslatorError.http(http.statusCode)
        }
        let parsed = try GoogleResponse.parse(data)
        return TranslationResult(original: text, text: parsed.text,
                           sourceLanguage: parsed.source, targetLanguage: target)
    }

    private func send(_ req: URLRequest, service: String) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: req)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost:
                throw TranslatorError.network("No internet connection.")
            case .timedOut:
                throw TranslatorError.network("\(service) didn't answer within 8 seconds.")
            default:
                throw TranslatorError.network(error.localizedDescription)
            }
        }
    }
}
