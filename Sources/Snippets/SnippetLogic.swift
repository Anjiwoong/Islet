import Foundation

// 스니펫의 순수 로직 (테스트 대상): 키 → 글자, 약어 찾기, 변수 채우기, 한글 두벌식 조합 글자 수.

/// 물리 키(US 배열 기준) → ASCII 글자. 입력기(한글·영문)와 상관없이 같은 키는 같은 글자로 본다.
/// 그래서 한글 입력 중에 ;mail 을 쳐도(화면에는 ;ㅡ먀ㅣ) 약어 ;mail 로 알아본다.
public enum SnippetKeyMap {
    private static let plain: [UInt16: Character] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q", 13: "w", 14: "e", 15: "r",
        16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "o", 32: "u", 33: "[", 34: "i", 35: "p", 37: "l", 38: "j", 39: "'", 40: "k", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "n", 46: "m", 47: ".", 50: "`",
    ]
    private static let shifted: [Character: Character] = [
        "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(", "0": ")", "-": "_", "=": "+",
        "[": "{", "]": "}", ";": ":", "'": "\"", "\\": "|", ",": "<", ".": ">", "/": "?", "`": "~",
    ]

    public static func character(keyCode: UInt16, shift: Bool) -> Character? {
        guard let c = plain[keyCode] else { return nil }
        if shift { return c.isLetter ? Character(c.uppercased()) : shifted[c] ?? c }
        return c
    }

    /// 글자를 만들지 않고 입력 위치를 옮기거나 끊는 키 (방향키·리턴·탭·esc 등) → 버퍼를 비운다.
    public static let resetKeys: Set<UInt16> = [36, 48, 53, 76, 115, 116, 119, 121, 123, 124, 125, 126]
    public static let deleteKey: UInt16 = 51
    public static let space: UInt16 = 49
}

/// 최근에 친 글자 (키 기준) 버퍼.
public struct SnippetKeyBuffer: Equatable, Sendable {
    public private(set) var text = ""
    public static let capacity = 64

    public init() {}

    public mutating func append(_ c: Character) {
        text.append(c)
        if text.count > Self.capacity { text.removeFirst(text.count - Self.capacity) }
    }

    public mutating func deleteLast() { if !text.isEmpty { text.removeLast() } }
    public mutating func reset() { text = "" }

    /// 버퍼가 약어로 끝나면 그 약어 (가장 긴 것 우선). 약어 앞이 글자·숫자면 단어 중간으로 보고 건너뛴다.
    public func match(_ abbreviations: [String]) -> String? {
        for abbr in abbreviations.sorted(by: { $0.count > $1.count }) where !abbr.isEmpty && text.hasSuffix(abbr) {
            let before = text.dropLast(abbr.count).last
            // 약어가 기호로 시작하면(;mail) 앞 글자와 상관없이, 글자로 시작하면(addr) 단어 시작에서만.
            if let first = abbr.first, first.isLetter || first.isNumber, let before, before.isLetter || before.isNumber { continue }
            return abbr
        }
        return nil
    }
}

/// 확장 문장의 변수 채우기: {date} {time} {datetime} {clipboard} {weekday}.
public enum SnippetTemplate {
    public static let variables: [(token: String, title: String)] = [
        ("{date}", "날짜 (2026-12-02)"), ("{time}", "시각 (15:24)"), ("{datetime}", "날짜와 시각"),
        ("{weekday}", "요일 (수요일)"), ("{clipboard}", "지금 클립보드 글"),
    ]

    public static func expand(_ template: String, now: Date = Date(), clipboard: String? = nil,
                              locale: Locale = Locale(identifier: "ko_KR"), timeZone: TimeZone = .current) -> String {
        func format(_ pattern: String) -> String {
            let f = DateFormatter()
            f.locale = locale
            f.timeZone = timeZone
            f.dateFormat = pattern
            return f.string(from: now)
        }
        var result = template
        let values: [String: () -> String] = [
            "{date}": { format("yyyy-MM-dd") },
            "{time}": { format("HH:mm") },
            "{datetime}": { format("yyyy-MM-dd HH:mm") },
            "{weekday}": { format("EEEE") },
            "{clipboard}": { clipboard ?? "" },
        ]
        for (token, value) in values where result.contains(token) {
            result = result.replacingOccurrences(of: token, with: value())
        }
        return result
    }
}

/// 한글 두벌식 조합: 키 글자열을 한글 입력기가 화면에 만든 글자 수로 센다.
/// 한글 입력 중 약어를 지울 때 몇 글자를 지울지 정하는 데 쓴다 (예: ";mail" → ";ㅡ먀ㅣ" 4글자).
public enum HangulTwoSet {
    private static let consonants: [Character: Character] = [
        "q": "ㅂ", "w": "ㅈ", "e": "ㄷ", "r": "ㄱ", "t": "ㅅ", "a": "ㅁ", "s": "ㄴ", "d": "ㅇ", "f": "ㄹ", "g": "ㅎ",
        "z": "ㅋ", "x": "ㅌ", "c": "ㅊ", "v": "ㅍ", "Q": "ㅃ", "W": "ㅉ", "E": "ㄸ", "R": "ㄲ", "T": "ㅆ",
    ]
    private static let vowels: [Character: Character] = [
        "y": "ㅛ", "u": "ㅕ", "i": "ㅑ", "o": "ㅐ", "p": "ㅔ", "h": "ㅗ", "j": "ㅓ", "k": "ㅏ", "l": "ㅣ", "b": "ㅠ", "n": "ㅜ", "m": "ㅡ",
        "O": "ㅒ", "P": "ㅖ",
    ]
    private static let compoundVowels: Set<String> = ["ㅗㅏ", "ㅗㅐ", "ㅗㅣ", "ㅜㅓ", "ㅜㅔ", "ㅜㅣ", "ㅡㅣ"]
    private static let compoundFinals: Set<String> = ["ㄱㅅ", "ㄴㅈ", "ㄴㅎ", "ㄹㄱ", "ㄹㅁ", "ㄹㅂ", "ㄹㅅ", "ㄹㅌ", "ㄹㅍ", "ㄹㅎ", "ㅂㅅ"]
    private static let notFinal: Set<Character> = ["ㄸ", "ㅃ", "ㅉ"]

    /// 키 글자 → 자모 (대문자는 쌍자음·ㅒ·ㅖ 가 아니면 소문자와 같다).
    static func jamo(_ c: Character) -> (Character, isVowel: Bool)? {
        if let j = consonants[c] { return (j, false) }
        if let j = vowels[c] { return (j, true) }
        let lower = Character(c.lowercased())
        if lower != c, let j = consonants[lower] { return (j, false) }
        if lower != c, let j = vowels[lower] { return (j, true) }
        return nil
    }

    private enum State {
        case empty
        case initial
        case vowelOnly(String)
        case syllable(vowel: String)
        case withFinal(vowel: String, final: String)
    }

    /// 두벌식으로 쳤을 때 화면에 남는 글자 수.
    public static func visibleLength(of keys: String) -> Int {
        var count = 0
        var state = State.empty
        for key in keys {
            guard let (j, isVowel) = jamo(key) else {
                count += 1
                state = .empty
                continue
            }
            let s = String(j)
            if isVowel {
                switch state {
                case .initial:
                    state = .syllable(vowel: s)
                case .syllable(let v) where v.count == 1 && compoundVowels.contains(v + s):
                    state = .syllable(vowel: v + s)
                case .vowelOnly(let v) where v.count == 1 && compoundVowels.contains(v + s):
                    state = .vowelOnly(v + s)
                case .withFinal:
                    // 받침이 다음 글자의 첫소리로 넘어간다 (겹받침이면 뒤 자음만).
                    count += 1
                    state = .syllable(vowel: s)
                default:
                    count += 1
                    state = .vowelOnly(s)
                }
            } else {
                switch state {
                case .syllable(let v) where !notFinal.contains(j):
                    state = .withFinal(vowel: v, final: s)
                case .withFinal(let v, let f) where f.count == 1 && compoundFinals.contains(f + s):
                    state = .withFinal(vowel: v, final: f + s)
                default:
                    count += 1
                    state = .initial
                }
            }
        }
        return count
    }
}
