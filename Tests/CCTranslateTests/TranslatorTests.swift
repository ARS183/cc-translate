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

    func testFormEncode() {
        XCTAssertEqual(TextPrep.formEncode("a b&c=你+"), "a%20b%26c%3D%E4%BD%A0%2B")
    }

    func testParseGoogleResponse() throws {
        let json = #"[[["你好世界。","Hello world. ",null,null,10],["这是第二句话。","This is a second sentence.",null,null,3,null,null,[[]],[[["6ffa","en_zh_2023q1.md"]]]]],null,"en",null,null,null,1,[],[["en"],null,[1],["en"]]]"#
        let parsed = try GoogleResponse.parse(Data(json.utf8))
        XCTAssertEqual(parsed.text, "你好世界。这是第二句话。")
        XCTAssertEqual(parsed.source, "en")
    }

    func testParseBadResponseThrows() {
        XCTAssertThrowsError(try GoogleResponse.parse(Data("<html>".utf8)))
        XCTAssertThrowsError(try GoogleResponse.parse(Data("[[]]".utf8)))
    }

    func testErrorMessages() {
        XCTAssertEqual(TranslatorError.http(429).errorDescription,
                       "Google returned 429 (too many requests). Try again in a minute.")
        XCTAssertEqual(TextPrep.languageName("zh-CN"), "中文")
        XCTAssertEqual(TextPrep.languageName("en"), "English")
    }
}
