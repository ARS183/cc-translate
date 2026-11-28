import Foundation

/// DeepL API client pieces (https://developers.deepl.com).
/// Free keys end in ":fx" and use api-free.deepl.com; Pro keys use api.deepl.com.
public enum DeepL {
    public struct Usage: Equatable, Sendable {
        public let used: Int
        public let limit: Int
    }

    public static func baseURL(forKey key: String) -> URL {
        URL(string: key.hasSuffix(":fx") ? "https://api-free.deepl.com" : "https://api.deepl.com")!
    }

    /// Our target codes ("en", "zh-CN") → DeepL target codes.
    public static func targetCode(for target: String) -> String {
        target == "en" ? "EN-US" : "ZH"
    }

    public static func translateRequest(text: String, target: String, key: String) -> URLRequest {
        var req = URLRequest(url: baseURL(forKey: key).appendingPathComponent("v2/translate"))
        req.httpMethod = "POST"
        req.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["text": [text], "target_lang": targetCode(for: target)]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return req
    }

    public static func usageRequest(key: String) -> URLRequest {
        var req = URLRequest(url: baseURL(forKey: key).appendingPathComponent("v2/usage"))
        req.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        return req
    }

    /// Parses `{"translations":[{"detected_source_language":"EN","text":"…"}]}`.
    /// The source language comes back lowercased ("en", "zh").
    public static func parseTranslation(_ data: Data) throws -> (text: String, source: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (root["translations"] as? [[String: Any]])?.first,
              let text = first["text"] as? String, !text.isEmpty else {
            throw TranslatorError.deepLBadResponse
        }
        return (text, (first["detected_source_language"] as? String)?.lowercased())
    }

    /// Parses `{"character_count":180118,"character_limit":500000}`.
    public static func parseUsage(_ data: Data) throws -> Usage {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let used = root["character_count"] as? Int,
              let limit = root["character_limit"] as? Int else {
            throw TranslatorError.deepLBadResponse
        }
        return Usage(used: used, limit: limit)
    }

    /// Short reason shown in the popup when DeepL failed and Google answered instead.
    public static func fallbackNote(for error: Error) -> String {
        switch error as? TranslatorError {
        case .deepLKeyMissing: return "DeepL key not set"
        case .deepLHTTP(403): return "DeepL key rejected"
        case .deepLHTTP(456): return "DeepL quota used up"
        case .deepLHTTP(429): return "DeepL busy"
        case .deepLHTTP(let code): return "DeepL error \(code)"
        case .deepLBadResponse: return "DeepL reply unreadable"
        case .network: return "DeepL unreachable"
        default: return "DeepL failed"
        }
    }
}
