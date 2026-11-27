import Foundation

// MARK: - Model

public struct TranslationResult: Equatable, Sendable {
    public let original: String
    public let text: String
    /// Language Google detected for the input, e.g. "en", "zh-CN".
    public let sourceLanguage: String?
    public let targetLanguage: String
}

public enum TranslatorError: LocalizedError, Equatable {
    case emptyInput
    case http(Int)
    case badResponse
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "No text selected."
        case .http(429): return "Google returned 429 (too many requests). Try again in a minute."
        case .http(let code): return "Google returned HTTP \(code)."
        case .badResponse: return "Couldn't read Google's response."
        case .network(let message): return message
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

    private var session: URLSession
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
        let target = TextPrep.targetLanguage(for: text)
        var result = try await cachedOrFetch(text, target: target)
        // Heuristic guessed the input's own language (e.g. "I love 中国" judged Chinese
        // but Google says English): flip direction once.
        if let src = result.sourceLanguage, src.prefix(2) == target.prefix(2) {
            result = try await cachedOrFetch(text, target: target == "en" ? "zh-CN" : "en")
        }
        return result
    }

    /// Opens the TLS connection ahead of time so the first translation is fast.
    public func warmUp() {
        guard Date().timeIntervalSince(lastNetworkUse) > 30 else { return }
        replaceSession()
        lastNetworkUse = Date()
        var req = URLRequest(url: URL(string: "https://translate.googleapis.com/")!)
        req.httpMethod = "HEAD"
        session.dataTask(with: req).resume()
    }

    private func cachedOrFetch(_ text: String, target: String) async throws -> TranslationResult {
        let key = target + "\u{1}" + text
        if let hit = cache[key] { return hit }
        let result = try await fetch(text, target: target)
        cache[key] = result
        cacheOrder.append(key)
        if cacheOrder.count > cacheLimit { cache.removeValue(forKey: cacheOrder.removeFirst()) }
        return result
    }

    private func fetch(_ text: String, target: String) async throws -> TranslationResult {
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
        var (data, response) = try await send(req)
        if (response as? HTTPURLResponse)?.statusCode == 429 {
            // Most likely the HTTP/3 path; retry once on a brand-new connection.
            replaceSession()
            (data, response) = try await send(req)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw TranslatorError.http(http.statusCode)
        }
        let parsed = try GoogleResponse.parse(data)
        return TranslationResult(original: text, text: parsed.text,
                           sourceLanguage: parsed.source, targetLanguage: target)
    }

    private func send(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: req)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost:
                throw TranslatorError.network("No internet connection.")
            case .timedOut:
                throw TranslatorError.network("Google didn't answer within 8 seconds.")
            default:
                throw TranslatorError.network(error.localizedDescription)
            }
        }
    }
}
