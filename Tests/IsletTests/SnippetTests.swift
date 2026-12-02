import XCTest
@testable import Snippets

final class SnippetTests: XCTestCase {
    func testHangulVisibleLength() {
        // ;mail → ;ㅡ먀ㅣ
        XCTAssertEqual(HangulTwoSet.visibleLength(of: ";mail"), 4)
        // gksrmf → 한글
        XCTAssertEqual(HangulTwoSet.visibleLength(of: "gksrmf"), 2)
        // dkssud → 안녕
        XCTAssertEqual(HangulTwoSet.visibleLength(of: "dkssud"), 2)
        // ;thx → ;쏘ㅌ? t=ㅅ h=ㅗ x=ㅌ → ;소ㅌ 가 아니라 '솥' (ㅌ 받침) → 2
        XCTAssertEqual(HangulTwoSet.visibleLength(of: ";thx"), 2)
        // 겹모음: rhk → 과
        XCTAssertEqual(HangulTwoSet.visibleLength(of: "rhk"), 1)
        // 겹받침 뒤 모음: dlfrdj → 읽어 (ㄹㄱ 받침에서 ㄱ 이 넘어감)
        XCTAssertEqual(HangulTwoSet.visibleLength(of: "dlfrdj"), 2)
        // 쌍자음은 받침이 안 되는 것: Qk → 빠, gkQ → 하ㅃ
        XCTAssertEqual(HangulTwoSet.visibleLength(of: "Qk"), 1)
        XCTAssertEqual(HangulTwoSet.visibleLength(of: "gkQ"), 2)
        // 숫자·기호는 한 글자씩
        XCTAssertEqual(HangulTwoSet.visibleLength(of: ";12"), 3)
    }

    func testKeyMap() {
        XCTAssertEqual(SnippetKeyMap.character(keyCode: 41, shift: false), ";")
        XCTAssertEqual(SnippetKeyMap.character(keyCode: 46, shift: false), "m")
        XCTAssertEqual(SnippetKeyMap.character(keyCode: 46, shift: true), "M")
        XCTAssertEqual(SnippetKeyMap.character(keyCode: 18, shift: true), "!")
        XCTAssertNil(SnippetKeyMap.character(keyCode: 123, shift: false))
    }

    func testBufferMatch() {
        var b = SnippetKeyBuffer()
        for c in "hello ;mai" { b.append(c) }
        XCTAssertNil(b.match([";mail"]))
        b.append("l")
        XCTAssertEqual(b.match([";mail", ";m"]), ";mail") // 긴 것 우선
        b.deleteLast()
        XCTAssertNil(b.match([";mail"]))
        // 글자로 시작하는 약어는 단어 시작에서만
        var w = SnippetKeyBuffer()
        for c in "readdr" { w.append(c) }
        XCTAssertNil(w.match(["addr"]))
        w.reset()
        for c in "x addr" { w.append(c) }
        XCTAssertEqual(w.match(["addr"]), "addr")
        // 기호로 시작하는 약어는 단어 중간에서도
        var s = SnippetKeyBuffer()
        for c in "abc;thx" { s.append(c) }
        XCTAssertEqual(s.match([";thx"]), ";thx")
    }

    func testTemplateVariables() {
        let date = ISO8601DateFormatter().date(from: "2026-12-02T06:24:00Z")!
        let seoul = TimeZone(identifier: "Asia/Seoul")!
        XCTAssertEqual(SnippetTemplate.expand("{date} {time}", now: date, timeZone: seoul), "2026-12-02 15:24")
        XCTAssertEqual(SnippetTemplate.expand("{weekday}", now: date, timeZone: seoul), "수요일")
        XCTAssertEqual(SnippetTemplate.expand("붙임: {clipboard}", clipboard: "abc"), "붙임: abc")
        XCTAssertEqual(SnippetTemplate.expand("그대로 {unknown}"), "그대로 {unknown}")
    }

    @MainActor
    func testStoreFoldersAndValidation() {
        let store = SnippetStore(defaults: UserDefaults(suiteName: "islet.test.snip.\(UUID().uuidString)")!)
        XCTAssertFalse(store.values.enabled)
        XCTAssertNotNil(store.active[";thx"])
        store.addFolder("업무")
        let s = store.add(folder: "업무")
        var edited = s
        edited.abbreviation = ";mail"
        edited.expansion = "me@example.com"
        store.update(edited)
        XCTAssertEqual(store.active[";mail"]?.expansion, "me@example.com")
        store.removeFolder("업무")
        XCTAssertNil(store.values.snippets.first { $0.id == s.id }?.folder)
        XCTAssertFalse(SnippetStore.isValidAbbreviation("a"))
        XCTAssertFalse(SnippetStore.isValidAbbreviation("한글"))
        XCTAssertFalse(SnippetStore.isValidAbbreviation("; m"))
        XCTAssertTrue(SnippetStore.isValidAbbreviation(";m"))
    }
}
