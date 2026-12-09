import Foundation

/// 검색어와 이름이 얼마나 맞는지 점수로 (순수 함수 — 테스트 대상). 맞지 않으면 nil.
///
/// 점수 단계 (높을수록 위):
/// - 1000 완전히 같음 · 900 앞부분 · 860 한글 앞부분(초성·치는 중인 마지막 글자 포함) · 820 단어 앞부분
/// - 780 여러 낱말이 각각 이름의 낱말 앞부분과 맞음 · 760 단어 머리글자("vsc" → Visual Studio Code) · 700 가운데 포함 · 660 한글 가운데 포함
/// - 300~400 글자 순서만 맞음 (두 글자 이상)
/// 같은 단계에서는 이름이 짧을수록 조금 위. 자판을 바꿔 친 검색어(한영 오타)는 조금 낮게 친다.
public enum SearchMatcher {
    /// 한영 자판을 잘못 두고 친 것으로 보고 바꾼 검색어에 빼는 점수.
    public static let layoutPenalty = 40

    /// 이름 여러 개(현지화 이름·영문 이름 등) 중 가장 잘 맞는 점수. 자판을 바꾼 검색어도 함께 본다.
    public static func score(query: String, names: [String]) -> Int? {
        let variants = queryVariants(query)
        var best: Int?
        for (text, penalty) in variants {
            for name in names {
                // 자판을 바꿔 본 검색어는 글자 순서만 맞는 약한 일치를 쓰지 않는다 (엉뚱한 결과가 끼지 않게).
                guard let s = score(normalizedQuery: text, name: normalize(name), fuzzy: penalty == 0) else { continue }
                best = max(best ?? Int.min, s - penalty)
            }
        }
        return best
    }

    /// 검색어 하나와 이름 하나 (둘 다 정리된 상태).
    static func score(normalizedQuery q: String, name: String, fuzzy: Bool = true) -> Int? {
        guard !q.isEmpty, !name.isEmpty else { return nil }
        let lengthPenalty = min(name.count, 40)
        if name == q { return 1000 }
        if name.hasPrefix(q) { return 900 - lengthPenalty }
        let compactName = name.filter { !$0.isWhitespace }
        let compactQuery = q.filter { !$0.isWhitespace }
        if compactQuery.count >= 2, compactName.hasPrefix(compactQuery) { return 880 - lengthPenalty }
        if hangulMatch(q, name, anchored: true) { return 860 - lengthPenalty }
        let words = self.words(name)
        if words.dropFirst().contains(where: { $0.hasPrefix(q) }) { return 820 - lengthPenalty }
        // 여러 낱말: 낱말마다 이름의 어느 낱말 앞부분과 맞으면 ("창 정렬 왼" → "창 정렬: 왼쪽 절반", "studio code").
        let queryWords = self.words(q)
        if queryWords.count >= 2, queryWords.allSatisfy({ qw in words.contains { $0.hasPrefix(qw) || hangulMatch(qw, $0, anchored: true) } }) {
            return 780 - lengthPenalty
        }
        if compactQuery.count >= 2, words.count >= 2, String(words.compactMap(\.first)).hasPrefix(compactQuery) {
            return 760 - lengthPenalty
        }
        if name.contains(q) { return 700 - lengthPenalty }
        if compactQuery.count >= 2, compactName.contains(compactQuery) { return 690 - lengthPenalty }
        if hangulMatch(q, name, anchored: false) { return 660 - lengthPenalty }
        if fuzzy, compactQuery.count >= 2, let gap = subsequenceGap(compactQuery, compactName) {
            return 400 - min(gap * 10, 100) - lengthPenalty
        }
        return nil
    }

    /// 비교용 정리: 소문자, 악센트 없애기, 앞뒤 공백 제거. 한글 음절은 그대로(NFC).
    public static func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
    }

    /// 비교할 검색어들: 그대로 + (두 글자 이상이면) 자판을 바꿔 본 것.
    public static func queryVariants(_ query: String) -> [(text: String, penalty: Int)] {
        let q = normalize(query)
        guard !q.isEmpty else { return [] }
        var result: [(String, Int)] = [(q, 0)]
        guard q.filter({ !$0.isWhitespace }).count >= 2 else { return result }
        if Hangul.containsHangul(q) {
            let english = normalize(Hangul.qwertyFromHangul(q))
            if english != q, english.contains(where: \.isLetter) { result.append((english, layoutPenalty)) }
        } else if q.contains(where: { $0.isASCII && $0.isLetter }) {
            // 대소문자에 따라 쌍자음이 달라지므로 쳤던 그대로 바꾼다.
            let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
            let korean = Hangul.hangulFromQwerty(raw)
            if korean.contains(where: Hangul.isSyllable) { result.append((korean, layoutPenalty)) }
        }
        return result
    }

    /// 한글을 고려한 비교: 검색어의 자음은 이름 음절의 초성과, 검색어 마지막 음절은 치는 중일 수 있으니
    /// 받침이 아직 없거나 다음 글자 초성이 받침으로 붙은 경우도 맞는 것으로 본다.
    static func hangulMatch(_ q: String, _ name: String, anchored: Bool) -> Bool {
        guard Hangul.containsHangul(q) else { return false }
        let qs = Array(q), ns = Array(name)
        guard qs.count <= ns.count else { return false }
        let starts = anchored ? [0] : Array(0...(ns.count - qs.count))
        for start in starts {
            var ok = true
            for i in 0..<qs.count {
                let next = start + i + 1 < ns.count ? ns[start + i + 1] : nil
                if !charMatches(qs[i], ns[start + i], isLast: i == qs.count - 1, next: next) { ok = false; break }
            }
            if ok { return true }
        }
        return false
    }

    static func charMatches(_ q: Character, _ n: Character, isLast: Bool, next: Character?) -> Bool {
        if q == n { return true }
        if Hangul.isConsonantJamo(q) { return Hangul.initial(of: n) == q }
        guard isLast, let qd = Hangul.decompose(q), let nd = Hangul.decompose(n),
              qd.cho == nd.cho, qd.jung == nd.jung else { return false }
        // "카카오토" → "톡" (받침을 아직 안 침)
        if qd.jong == 0 { return true }
        // "카카옽" → "오톡" 처럼 다음 글자 초성이 받침으로 잠깐 붙은 경우
        if nd.jong == 0, let next, let jong = Hangul.jongseong[qd.jong] { return Hangul.initial(of: next) == jong }
        return false
    }

    /// 단어로 나누기: 공백·기호 경계 ("visual studio-code" → visual, studio, code).
    static func words(_ name: String) -> [String] {
        name.split(whereSeparator: { $0.isWhitespace || "-_./()·:&+".contains($0) }).map(String.init)
    }

    /// q 의 글자가 순서대로 name 에 모두 있으면 사이에 끼운 글자 수.
    static func subsequenceGap(_ q: String, _ name: String) -> Int? {
        var gap = 0
        var started = false
        var qi = q.startIndex
        for c in name {
            guard qi < q.endIndex else { break }
            if c == q[qi] {
                started = true
                qi = q.index(after: qi)
            } else if started {
                gap += 1
            }
        }
        return qi == q.endIndex ? gap : nil
    }
}
