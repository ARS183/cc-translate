import XCTest
@testable import CCTranslateCore

final class TranslatorTests: XCTestCase {
    func testTargetLanguage() {
        XCTAssertEqual(TextPrep.targetLanguage(for: "Hello world"), "zh-CN")
        XCTAssertEqual(TextPrep.targetLanguage(for: "你好世界"), "en")
        XCTAssertEqual(TextPrep.targetLanguage(for: "我用Python写script"), "en")
        XCTAssertEqual(TextPrep.targetLanguage(for: "这个API的response格式不对"), "en")
        XCTAssertEqual(TextPrep.targetLanguage(for: "The word 你好 means hello"), "zh-CN")
        XCTAssertEqual(TextPrep.targetLanguage(for: "Ça va très bien"), "zh-CN")
        XCTAssertEqual(TextPrep.targetLanguage(for: "こんにちは世界"), "zh-CN")
        XCTAssertEqual(TextPrep.targetLanguage(for: "12345"), "zh-CN")
    }

    func testNormalizeJoinsSoftWrappedLines() {
        XCTAssertEqual(
            TextPrep.normalize("  This is a line that\ncontinues here.\n\nnew paragraph  "),
            "This is a line that continues here.\n\nnew paragraph")
    }

    func testNormalizeKeepsListsAndCapsLength() {
        XCTAssertEqual(TextPrep.normalize("Items:\n- one\n- two"), "Items:\n- one\n- two")
        XCTAssertEqual(TextPrep.normalize("First.\nSecond."), "First.\nSecond.")
        XCTAssertEqual(TextPrep.normalize(String(repeating: "a", count: 6000)).count, TextPrep.maxLength)
    }

    func testMessages() {
        XCTAssertEqual(TranslatorError.emptyInput.errorDescription, "No text selected.")
        XCTAssertEqual(TextPrep.languageName("zh-CN"), "中文")
        XCTAssertEqual(TextPrep.languageName("zh-Hans"), "中文")
        XCTAssertEqual(TextPrep.languageName("en"), "English")
    }
}
