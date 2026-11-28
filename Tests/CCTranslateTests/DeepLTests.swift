import XCTest
@testable import CCTranslateCore

final class DeepLTests: XCTestCase {
    func testEndpointDependsOnKeyType() {
        XCTAssertEqual(DeepL.baseURL(forKey: "abc-123:fx").host, "api-free.deepl.com")
        XCTAssertEqual(DeepL.baseURL(forKey: "abc-123").host, "api.deepl.com")
    }

    func testTargetCodes() {
        XCTAssertEqual(DeepL.targetCode(for: "en"), "EN-US")
        XCTAssertEqual(DeepL.targetCode(for: "zh-CN"), "ZH")
    }

    func testTranslateRequest() throws {
        let req = DeepL.translateRequest(text: "Hello", target: "zh-CN", key: "k:fx")
        XCTAssertEqual(req.url?.absoluteString, "https://api-free.deepl.com/v2/translate")
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "DeepL-Auth-Key k:fx")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(req.httpBody)) as? [String: Any])
        XCTAssertEqual(body["text"] as? [String], ["Hello"])
        XCTAssertEqual(body["target_lang"] as? String, "ZH")
    }

    func testUsageRequest() {
        let req = DeepL.usageRequest(key: "pro-key")
        XCTAssertEqual(req.url?.absoluteString, "https://api.deepl.com/v2/usage")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "DeepL-Auth-Key pro-key")
    }

    func testParseTranslation() throws {
        let json = #"{"translations":[{"detected_source_language":"EN","text":"你好，世界！"}]}"#
        let parsed = try DeepL.parseTranslation(Data(json.utf8))
        XCTAssertEqual(parsed.text, "你好，世界！")
        XCTAssertEqual(parsed.source, "en")
        XCTAssertThrowsError(try DeepL.parseTranslation(Data(#"{"message":"Wrong endpoint"}"#.utf8)))
    }

    func testParseUsage() throws {
        let usage = try DeepL.parseUsage(Data(#"{"character_count":180118,"character_limit":500000}"#.utf8))
        XCTAssertEqual(usage, DeepL.Usage(used: 180118, limit: 500000))
    }

    func testFallbackNotesAndMessages() {
        XCTAssertEqual(DeepL.fallbackNote(for: TranslatorError.deepLHTTP(403)), "DeepL key rejected")
        XCTAssertEqual(DeepL.fallbackNote(for: TranslatorError.deepLHTTP(456)), "DeepL quota used up")
        XCTAssertEqual(DeepL.fallbackNote(for: TranslatorError.deepLKeyMissing), "DeepL key not set")
        XCTAssertEqual(DeepL.fallbackNote(for: TranslatorError.network("x")), "DeepL unreachable")
        XCTAssertEqual(TranslatorError.deepLHTTP(456).errorDescription,
                       "DeepL's monthly character quota is used up (HTTP 456).")
    }

    func testLanguageNamesForDeepLCodes() {
        XCTAssertEqual(TextPrep.languageName("zh"), "中文")
        XCTAssertEqual(TextPrep.languageName("en"), "English")
    }
}
