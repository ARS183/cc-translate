import Foundation
import NaturalLanguage
import Translation

/// Apple's on-device translator (the engine Safari uses): free, offline, private.
public enum AppleEngine {
    /// Our target codes ("en", "zh-CN") → Apple languages.
    public static func language(forTarget target: String) -> Locale.Language {
        Locale.Language(identifier: target == "en" ? "en" : "zh-Hans")
    }

    /// Best guess at the input language as a BCP-47 code ("en", "zh-Hans", "ja", …).
    /// Apple's API needs the source language up front.
    public static func detectSource(_ text: String, target: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let lang = recognizer.dominantLanguage, lang != .undetermined { return lang.rawValue }
        return target == "en" ? "zh-Hans" : "en"
    }
}

/// Keeps one translation session per language pair, so only the first
/// translation in each direction pays the model start-up cost.
@available(macOS 26.0, *)
@MainActor
final class AppleSessions {
    private var sessions: [String: TranslationSession] = [:]
    private let availability = LanguageAvailability()

    func translate(_ text: String, from source: String, to target: Locale.Language) async throws -> String {
        let sourceLanguage = Locale.Language(identifier: source)
        let key = source + ">" + target.minimalIdentifier
        if sessions[key] == nil {
            switch await availability.status(from: sourceLanguage, to: target) {
            case .installed: break
            case .supported: throw TranslatorError.appleNotInstalled
            default: throw TranslatorError.appleUnsupported
            }
            sessions[key] = TranslationSession(installedSource: sourceLanguage, target: target)
        }
        do {
            return try await sessions[key]!.translate(text).targetText
        } catch {
            sessions[key] = nil
            throw TranslatorError.appleFailed(error.localizedDescription)
        }
    }
}
