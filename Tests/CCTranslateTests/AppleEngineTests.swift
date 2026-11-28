import Translation
import XCTest
@testable import CCTranslateCore

final class AppleEngineTests: XCTestCase {
    func testTargetLanguages() {
        XCTAssertEqual(AppleEngine.language(forTarget: "en").minimalIdentifier, "en")
        XCTAssertEqual(AppleEngine.language(forTarget: "zh-CN").maximalIdentifier.hasPrefix("zh-Hans"), true)
    }

    func testDetectSource() {
        XCTAssertEqual(AppleEngine.detectSource("The quick brown fox jumps over the lazy dog.", target: "zh-CN"), "en")
        XCTAssertEqual(AppleEngine.detectSource("我用Python写了一个脚本来处理数据。", target: "en"), "zh-Hans")
        XCTAssertEqual(AppleEngine.detectSource("12345", target: "zh-CN"), "en")
    }

    func testFallbackChains() {
        XCTAssertEqual(Engine.google.fallbackChain, [.google, .apple])
        XCTAssertEqual(Engine.deepl.fallbackChain, [.deepl, .google, .apple])
        XCTAssertEqual(Engine.apple.fallbackChain, [.apple, .google])
    }

    func testNotes() {
        XCTAssertEqual(TranslatorError.note(for: .google, error: TranslatorError.http(429)), "Google 429")
        XCTAssertEqual(TranslatorError.note(for: .google, error: TranslatorError.googlePaused), "Google paused after 429")
        XCTAssertEqual(TranslatorError.note(for: .deepl, error: TranslatorError.deepLHTTP(456)), "DeepL quota used up")
        XCTAssertEqual(TranslatorError.note(for: .apple, error: TranslatorError.appleNotInstalled), "Apple language pack missing")
    }

    /// Runs only where Apple's English → Chinese pack is installed (it is on the dev Mac).
    @MainActor
    func testLiveAppleTranslationBothWays() async throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("needs macOS 26") }
        let status = await LanguageAvailability().status(from: Locale.Language(identifier: "en"),
                                                          to: Locale.Language(identifier: "zh-Hans"))
        guard status == .installed else { throw XCTSkip("Apple en→zh language pack not installed") }
        let translator = Translator()
        translator.engine = .apple
        let toChinese = try await translator.translate("Good morning")
        XCTAssertEqual(toChinese.engine, .apple)
        XCTAssertEqual(toChinese.targetLanguage, "zh-CN")
        XCTAssertNil(toChinese.note)
        let toEnglish = try await translator.translate("今天天气很好")
        XCTAssertEqual(toEnglish.engine, .apple)
        XCTAssertEqual(toEnglish.targetLanguage, "en")
    }
}
