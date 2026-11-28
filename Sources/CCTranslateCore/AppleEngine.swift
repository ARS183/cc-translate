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
@MainActor
final class AppleSessions {
    private var sessions: [String: TranslationSession] = [:]
    private var warming: [String: Task<Void, Never>] = [:]
    private var warmingStarted: Set<String> = []
    private let availability = LanguageAvailability()

    /// Translates `sample` once so the session and Apple's model are loaded before the
    /// first real translation. Warm-ups run one after another.
    func warmUp(from source: String, to target: Locale.Language, sample: String) {
        let key = source + ">" + target.minimalIdentifier
        guard sessions[key] == nil, warming[key] == nil else { return }
        let previous = warming.values.first
        warming[key] = Task(priority: .utility) { @MainActor in
            await previous?.value
            defer { self.warming[key] = nil; self.warmingStarted.remove(key) }
            guard !Task.isCancelled else { return }
            self.warmingStarted.insert(key)
            _ = try? await self.run(sample, from: source, to: target)
        }
    }

    func translate(_ text: String, from source: String, to target: Locale.Language) async throws -> String {
        let key = source + ">" + target.minimalIdentifier
        if let warm = warming[key] {
            if warmingStarted.contains(key) {
                await warm.value  // already loading this model: let it finish rather than race it
            } else {
                warm.cancel()     // not started yet: translating now is the faster warm-up
                warming[key] = nil
            }
        }
        return try await run(text, from: source, to: target)
    }

    private func run(_ text: String, from source: String, to target: Locale.Language) async throws -> String {
        let sourceLanguage = Locale.Language(identifier: source)
        let key = source + ">" + target.minimalIdentifier
        if sessions[key] == nil {
            switch await availability.status(from: sourceLanguage, to: target) {
            case .installed: break
            case .supported: throw TranslatorError.languagePackMissing
            default: throw TranslatorError.unsupportedLanguage
            }
            sessions[key] = TranslationSession(installedSource: sourceLanguage, target: target)
        }
        do {
            return try await sessions[key]!.translate(text).targetText
        } catch {
            sessions[key] = nil
            throw TranslatorError.failed(error.localizedDescription)
        }
    }
}
