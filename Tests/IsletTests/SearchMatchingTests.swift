import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Search


final class HangulTests: XCTestCase {
    func testInitials() {
        XCTAssertEqual(Hangul.initials("카카오톡"), "ㅋㅋㅇㅌ")
        XCTAssertEqual(Hangul.initials("계산기 Pro"), "ㄱㅅㄱ Pro")
        XCTAssertTrue(Hangul.isInitialsOnly("ㅋㅋㅇ"))
        XCTAssertTrue(Hangul.isInitialsOnly("ㄱ ㅅ"))
        XCTAssertFalse(Hangul.isInitialsOnly("ㅋ카"))
        XCTAssertFalse(Hangul.isInitialsOnly(""))
    }

    func testQwertyToHangul() {
        XCTAssertEqual(Hangul.hangulFromQwerty("zkzkdhxhr"), "카카오톡")
        XCTAssertEqual(Hangul.hangulFromQwerty("dkssudgktpdy"), "안녕하세요")
        XCTAssertEqual(Hangul.hangulFromQwerty("rPtksrl"), "계산기")
        // 쌍자음·겹모음·겹받침, 받침이 다음 음절로 넘어가기
        XCTAssertEqual(Hangul.hangulFromQwerty("Rhcl"), "꼬치")
        XCTAssertEqual(Hangul.hangulFromQwerty("dhkswjs"), "완전")
        XCTAssertEqual(Hangul.hangulFromQwerty("dlfrdj"), "읽어")
        XCTAssertEqual(Hangul.hangulFromQwerty("rkqt"), "값")
        XCTAssertEqual(Hangul.hangulFromQwerty("gks rmf"), "한 글")
        // 자음만 / 모음만
        XCTAssertEqual(Hangul.hangulFromQwerty("zz"), "ㅋㅋ")
        XCTAssertEqual(Hangul.hangulFromQwerty("k"), "ㅏ")
    }

    func testHangulToQwerty() {
        XCTAssertEqual(Hangul.qwertyFromHangul("ㅊㅗㄱㅐㅡㄷ"), "chrome")
        XCTAssertEqual(Hangul.qwertyFromHangul("초개ㅡㄷ"), "chrome")
        XCTAssertEqual(Hangul.hangulFromQwerty("chrome"), "초개ㅡㄷ")
        XCTAssertEqual(Hangul.qwertyFromHangul("ㄴㅣㅁ차"), "slack")
        XCTAssertEqual(Hangul.qwertyFromHangul("값"), "rkqt")
        XCTAssertEqual(Hangul.qwertyFromHangul("완"), "dhks")
        XCTAssertEqual(Hangul.qwertyFromHangul("abc 1"), "abc 1")
        // 쌍자음은 소문자 키로 되돌리지 않는다 (ㄲ → R 가 아니라 shift 를 눌렀던 키)
        XCTAssertEqual(Hangul.qwertyFromHangul("ㄲ"), "R")
    }
}

final class SearchMatcherTests: XCTestCase {
    private func score(_ q: String, _ names: String...) -> Int? { SearchMatcher.score(query: q, names: names) }

    func testExactAndPrefixBeatContains() {
        let exact = score("메모", "메모")!
        let prefix = score("메모", "메모장")!
        let contains = score("메모", "음성 메모")!
        XCTAssertGreaterThan(exact, prefix)
        XCTAssertGreaterThan(prefix, contains)
        XCTAssertNil(score("메모", "계산기"))
    }

    func testCaseAndWordPrefix() {
        XCTAssertNotNil(score("SAF", "Safari"))
        XCTAssertGreaterThan(score("code", "Visual Studio Code")!, score("ode", "Visual Studio Code")!)
        // 단어 머리글자
        XCTAssertNotNil(score("vsc", "Visual Studio Code"))
        XCTAssertGreaterThan(score("vsc", "Visual Studio Code")!, score("vsc", "Very Small Cat Pictures")! - 1000)
        // 여러 낱말 (기호 무시, 낱말마다 앞부분)
        XCTAssertNotNil(score("창 정렬 왼", "창 정렬: 왼쪽 절반"))
        XCTAssertNotNil(score("studio code", "Visual Studio Code"))
        XCTAssertNil(score("창 정렬 위", "창 정렬: 왼쪽 절반"))
        // 띄어쓰기 무시
        XCTAssertNotNil(score("시스템설정", "시스템 설정"))
    }

    func testInitialConsonants() {
        XCTAssertNotNil(score("ㅋㅋㅇ", "카카오톡"))
        XCTAssertNotNil(score("ㄱㅅㄱ", "계산기"))
        XCTAssertNil(score("ㄱㅅㅋ", "계산기"))
        // 가운데 초성
        XCTAssertNotNil(score("ㅅㄱ", "계산기"))
        // 앞부분이 맞으면 가운데보다 위
        XCTAssertGreaterThan(score("ㄱㅅ", "계산기")!, score("ㅅㄱ", "계산기")!)
        // 초성과 음절 섞기
        XCTAssertNotNil(score("카ㅋㅇ", "카카오톡"))
    }

    func testTypingInProgressSyllable() {
        // 받침을 아직 안 친 마지막 글자
        XCTAssertNotNil(score("카카오토", "카카오톡"))
        // 다음 글자 초성이 받침으로 잠깐 붙은 상태 ("카카오톡" 을 치다가 "카카옽")
        XCTAssertNotNil(score("카카옽", "카카오톡"))
        XCTAssertNotNil(score("캘린ㄷ", "캘린더"))
        XCTAssertNil(score("카카오타", "카카오톡"))
    }

    func testKeyboardLayoutMistakes() {
        // 영문 자판으로 친 한글
        XCTAssertNotNil(score("zkzkdhxhr", "카카오톡"))
        XCTAssertNotNil(score("rPtks", "계산기"))
        // 한글 자판으로 친 영문
        XCTAssertNotNil(score("ㅊㅗㄱㅐㅡㄷ", "Google Chrome", "Chrome"))
        XCTAssertNotNil(score("ㄴㅁㄹ", "Safari"))
        // 바로 친 것이 바꿔 친 것보다 위
        XCTAssertGreaterThan(score("chrome", "Chrome")!, score("ㅊㅗㄱㅐㅡㄷ", "Chrome")!)
        // 바꿔 친 검색어는 글자 순서만 맞는 약한 일치를 쓰지 않는다 (ㄱㅅㄱ → rtr 이 Directory 를 잡지 않게)
        XCTAssertNil(score("ㄱㅅㄱ", "Directory Utility"))
        // 한 글자는 바꿔 보지 않는다 ("g" 가 ㅎ 으로 시작하는 앱을 모두 잡지 않게)
        XCTAssertNil(score("g", "한글"))
    }

    func testKoreanAndEnglishNames() {
        // 앱 이름 목록(한국어·영어)에서 가장 잘 맞는 이름의 점수
        XCTAssertNotNil(score("calc", "계산기", "Calculator"))
        XCTAssertNotNil(score("계산", "계산기", "Calculator"))
        XCTAssertNotNil(score("kakao", "카카오톡", "KakaoTalk"))
    }

    func testShorterNameWinsWithinTier() {
        XCTAssertGreaterThan(score("note", "Notes")!, score("note", "Notes Helper Application")!)
    }

    func testSubsequence() {
        XCTAssertNotNil(score("sfr", "Safari"))
        XCTAssertNil(score("xyz", "Safari"))
    }
}

final class AppAliasesTests: XCTestCase {
    func testSystemAppHasKoreanAndEnglishNames() {
        let app = InstalledApp(path: "/System/Applications/Calculator.app", name: "계산기", bundleIdentifier: "com.apple.calculator", isSystem: true)
        let names = AppAliases.names(for: app)
        XCTAssertTrue(names.contains("Calculator"))
        XCTAssertTrue(names.contains("계산기"))
        XCTAssertEqual(AppAliases.unique(["A", "a", " ", "B"]), ["A", "B"])
    }
}
