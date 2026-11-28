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

    /// Runs only where Apple's English → Chinese pack is installed (it is on the dev Mac).
    @MainActor
    func testLiveTranslationBothWays() async throws {
        let status = await LanguageAvailability().status(from: Locale.Language(identifier: "en"),
                                                          to: Locale.Language(identifier: "zh-Hans"))
        guard status == .installed else { throw XCTSkip("Apple en→zh language pack not installed") }
        let translator = Translator()
        let toChinese = try await translator.translate("Good morning")
        XCTAssertEqual(toChinese.targetLanguage, "zh-CN")
        XCTAssertFalse(toChinese.text.isEmpty)
        let toEnglish = try await translator.translate("今天天气很好")
        XCTAssertEqual(toEnglish.targetLanguage, "en")
        XCTAssertFalse(toEnglish.text.isEmpty)
        // "I love 中国" counts as Chinese by character, but is detected as English: flips to Chinese.
        let mixed = try await translator.translate("I love 中国")
        XCTAssertEqual(mixed.targetLanguage, "zh-CN")
    }
}
