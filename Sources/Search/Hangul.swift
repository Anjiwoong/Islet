import Foundation

/// 한글 자모 도우미 (순수 함수 — 테스트 대상).
///
/// - 초성 뽑기: "카카오톡" → "ㅋㅋㅇㅌ"
/// - 두벌식 자판 변환: 영문 자판으로 친 한글("zkzkdhxhr" → "카카오톡")과 한글 자판으로 친 영문("ㅊㅗㄱㅐㅡㄷ" → "chrome")
public enum Hangul {
    static let syllableBase: UInt32 = 0xAC00
    static let syllableLast: UInt32 = 0xD7A3

    /// 초성 19자 (호환 자모).
    static let choseong: [Character] = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    /// 중성 21자.
    static let jungseong: [Character] = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    /// 종성 27자 (0번은 받침 없음).
    static let jongseong: [Character?] = [nil] + Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ").map { Optional($0) }

    /// 두벌식 자판: 영문 키 → 자모. 대문자는 쌍자음·ㅒ·ㅖ 만 따로 있고 나머지는 소문자와 같다.
    static let keyToJamo: [Character: Character] = [
        "r": "ㄱ", "R": "ㄲ", "s": "ㄴ", "e": "ㄷ", "E": "ㄸ", "f": "ㄹ", "a": "ㅁ", "q": "ㅂ", "Q": "ㅃ",
        "t": "ㅅ", "T": "ㅆ", "d": "ㅇ", "w": "ㅈ", "W": "ㅉ", "c": "ㅊ", "z": "ㅋ", "x": "ㅌ", "v": "ㅍ", "g": "ㅎ",
        "k": "ㅏ", "o": "ㅐ", "i": "ㅑ", "O": "ㅒ", "j": "ㅓ", "p": "ㅔ", "u": "ㅕ", "P": "ㅖ", "h": "ㅗ",
        "y": "ㅛ", "n": "ㅜ", "b": "ㅠ", "m": "ㅡ", "l": "ㅣ",
    ]
    static let jamoToKey: [Character: String] = {
        var map: [Character: String] = [:]
        for (key, jamo) in keyToJamo where map[jamo] == nil || key.isLowercase { map[jamo] = String(key) }
        // 겹모음·겹받침은 두 키로.
        for (pair, combined) in compoundVowelTable.merging(compoundFinalTable, uniquingKeysWith: { a, _ in a }) {
            map[combined] = pair.map { map[$0] ?? String($0) }.joined()
        }
        return map
    }()

    static let compoundVowelTable: [String: Character] = [
        "ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ",
    ]
    static let compoundFinalTable: [String: Character] = [
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ",
        "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ",
    ]

    /// 겹자모 → 구성 자모 (역변환·분해용).
    static let splitJamo: [Character: (Character, Character)] = {
        var map: [Character: (Character, Character)] = [:]
        for (key, value) in compoundVowelTable { map[value] = (key.first!, key.last!) }
        for (key, value) in compoundFinalTable { map[value] = (key.first!, key.last!) }
        return map
    }()

    static let consonants: Set<Character> = Set("ㄱㄲㄳㄴㄵㄶㄷㄸㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅃㅄㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static let vowels: Set<Character> = Set(jungseong)

    // MARK: - 분해

    /// 완성형 음절이면 (초성, 중성, 종성) 번호.
    static func decompose(_ c: Character) -> (cho: Int, jung: Int, jong: Int)? {
        guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1,
              scalar.value >= syllableBase, scalar.value <= syllableLast else { return nil }
        let index = Int(scalar.value - syllableBase)
        return (index / (21 * 28), (index % (21 * 28)) / 28, index % 28)
    }

    static func compose(cho: Int, jung: Int, jong: Int) -> Character {
        Character(UnicodeScalar(syllableBase + UInt32((cho * 21 + jung) * 28 + jong))!)
    }

    public static func isSyllable(_ c: Character) -> Bool { decompose(c) != nil }
    public static func isJamo(_ c: Character) -> Bool { consonants.contains(c) || vowels.contains(c) }
    public static func isConsonantJamo(_ c: Character) -> Bool { consonants.contains(c) }
    public static func containsHangul(_ s: String) -> Bool { s.contains { isSyllable($0) || isJamo($0) } }

    /// 음절의 초성 (음절이 아니면 nil).
    public static func initial(of c: Character) -> Character? {
        decompose(c).map { choseong[$0.cho] }
    }

    /// 초성만 뽑은 문자열. 한글 음절이 아닌 글자는 그대로 둔다.
    public static func initials(_ s: String) -> String {
        String(s.map { initial(of: $0) ?? $0 })
    }

    /// 검색어가 초성(자음)으로만 이루어졌는지 (공백 무시).
    public static func isInitialsOnly(_ s: String) -> Bool {
        let letters = s.filter { !$0.isWhitespace }
        return !letters.isEmpty && letters.allSatisfy { consonants.contains($0) }
    }

    /// 자모 단위로 푼 글자 (겹자모도 둘로). 음절이 아니면 그 글자 하나.
    static func jamoSequence(_ c: Character) -> [Character] {
        if let d = decompose(c) {
            var result = split(choseong[d.cho]) + split(jungseong[d.jung])
            if let jong = jongseong[d.jong] { result += split(jong) }
            return result
        }
        return split(c)
    }

    private static func split(_ c: Character) -> [Character] {
        if let pair = splitJamo[c] { return [pair.0, pair.1] }
        return [c]
    }

    // MARK: - 자판 변환

    /// 한글 자판 상태로 친 글자를 영문 자판 글자로 ("ㅊㅗㄱㅐㅡㄷ" → "chrome", "채개ㅡㄷ" → "chrome").
    public static func qwertyFromHangul(_ s: String) -> String {
        var out = ""
        for c in s {
            if isSyllable(c) || isJamo(c) {
                for jamo in jamoSequence(c) { out += jamoToKey[jamo] ?? String(jamo) }
            } else {
                out.append(c)
            }
        }
        return out
    }

    /// 영문 자판 상태로 친 글자를 두벌식 한글로 조합 ("dkssud" → "안녕", "zkzkdhxhr" → "카카오톡").
    public static func hangulFromQwerty(_ s: String) -> String {
        var composer = Composer()
        for c in s {
            if let jamo = keyToJamo[c] ?? keyToJamo[Character(c.lowercased())] {
                composer.input(jamo)
            } else {
                composer.flush()
                composer.output.append(c)
            }
        }
        composer.flush()
        return composer.output
    }

    /// 두벌식 조합기.
    struct Composer {
        var output = ""
        var cho: Character?
        var jung: Character?
        var jong: Character?

        mutating func input(_ jamo: Character) {
            if vowels.contains(jamo) { inputVowel(jamo) } else { inputConsonant(jamo) }
        }

        private mutating func inputConsonant(_ c: Character) {
            if cho != nil, jung != nil {
                if let current = jong {
                    if let combined = compoundFinalTable[String([current, c])] {
                        jong = combined
                    } else {
                        flush(); cho = c
                    }
                } else if jongseong.contains(c) {
                    jong = c
                } else {
                    flush(); cho = c // ㄸ·ㅃ·ㅉ 는 받침이 될 수 없다.
                }
            } else {
                flush()
                cho = c
            }
        }

        private mutating func inputVowel(_ v: Character) {
            if cho != nil, jung != nil, let current = jong {
                // 받침이 다음 음절의 초성으로 넘어간다 (겹받침이면 뒤의 것만).
                if let pair = splitJamo[current] {
                    jong = pair.0
                    flush(); cho = pair.1; jung = v
                } else {
                    jong = nil
                    flush(); cho = current; jung = v
                }
            } else if let current = jung {
                if let combined = compoundVowelTable[String([current, v])] {
                    jung = combined
                } else {
                    flush(); jung = v
                }
            } else {
                jung = v // 초성만 있거나 비어 있을 때.
            }
        }

        mutating func flush() {
            defer { cho = nil; jung = nil; jong = nil }
            if let c = cho, let v = jung,
               let ci = choseong.firstIndex(of: c), let vi = jungseong.firstIndex(of: v) {
                let ji = jong.flatMap { j in jongseong.firstIndex(of: j) } ?? 0
                output.append(compose(cho: ci, jung: vi, jong: ji))
                return
            }
            if let c = cho { output.append(c) }
            if let v = jung { output.append(v) }
        }
    }
}
