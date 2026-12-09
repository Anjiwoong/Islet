import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Search


final class WebKeywordTests: XCTestCase {
    let keywords = WebKeyword.defaults

    func testParse() throws {
        let match = try XCTUnwrap(WebKeywordParser.parse("g swift concurrency", keywords: keywords))
        XCTAssertEqual(match.keyword.keyword, "g")
        XCTAssertEqual(match.term, "swift concurrency")
        XCTAssertEqual(match.keyword.url(for: match.term)?.absoluteString, "https://www.google.com/search?q=swift%20concurrency")
        XCTAssertEqual(WebKeywordParser.parse("YT  노래 ", keywords: keywords)?.keyword.keyword, "yt")
        // 한글 자판 상태로 친 키워드
        XCTAssertEqual(WebKeywordParser.parse("ㅎ 날씨", keywords: keywords)?.keyword.keyword, "g")
        XCTAssertEqual(WebKeywordParser.parse("ㅛㅅ 노래", keywords: keywords)?.keyword.keyword, "yt")
        XCTAssertEqual(WebKeywordParser.parse("ㅜ 맛집", keywords: keywords)?.keyword.keyword, "n")
    }

    func testNotAKeyword() {
        XCTAssertNil(WebKeywordParser.parse("g", keywords: keywords))      // 검색어 없음
        XCTAssertNil(WebKeywordParser.parse("g   ", keywords: keywords))
        XCTAssertNil(WebKeywordParser.parse("google chrome", keywords: keywords))
        XCTAssertNil(WebKeywordParser.parse("safari", keywords: keywords))
    }

    func testHints() {
        XCTAssertEqual(WebKeywordParser.keywordHints("yt", keywords: keywords).map(\.keyword), ["yt"])
        XCTAssertEqual(WebKeywordParser.keywordHints("ㅛㅅ", keywords: keywords).map(\.keyword), ["yt"])
        XCTAssertTrue(WebKeywordParser.keywordHints("yt 노래", keywords: keywords).isEmpty)
    }

    func testURLEncodingAndValidation() {
        let custom = WebKeyword(keyword: "s", name: "예시", url: "https://example.com/find?q={query}&lang=ko")
        XCTAssertEqual(custom.url(for: "a&b c/d")?.absoluteString, "https://example.com/find?q=a%26b%20c%2Fd&lang=ko")
        XCTAssertEqual(custom.url(for: "한글")?.absoluteString, "https://example.com/find?q=%ED%95%9C%EA%B8%80&lang=ko")
        XCTAssertTrue(custom.isValid)
        XCTAssertFalse(WebKeyword(keyword: "a b", name: "", url: "https://x.com/{query}").isValid)
        XCTAssertFalse(WebKeyword(keyword: "x", name: "", url: "javascript:alert({query})").isValid)
        XCTAssertFalse(WebKeyword(keyword: "", name: "", url: "https://x.com/{query}").isValid)
    }
}
