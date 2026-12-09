import Foundation

/// 웹 검색 키워드 한 줄: "g 날씨" → 구글에서 '날씨' 검색. 설정에서 더하고 고칠 수 있다.
public struct WebKeyword: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// 검색창에 칠 낱말 (예: "g").
    public var keyword: String
    /// 보여 줄 이름 (예: "구글").
    public var name: String
    /// 검색 주소. `{query}` 자리에 검색어가 들어간다.
    public var url: String

    public init(id: UUID = UUID(), keyword: String, name: String, url: String) {
        self.id = id
        self.keyword = keyword
        self.name = name
        self.url = url
    }

    public static let placeholder = "{query}"

    public static let defaults: [WebKeyword] = [
        WebKeyword(keyword: "g", name: "구글", url: "https://www.google.com/search?q={query}"),
        WebKeyword(keyword: "n", name: "네이버", url: "https://search.naver.com/search.naver?query={query}"),
        WebKeyword(keyword: "yt", name: "유튜브", url: "https://www.youtube.com/results?search_query={query}"),
        WebKeyword(keyword: "d", name: "영어사전", url: "https://en.dict.naver.com/#/search?query={query}"),
        WebKeyword(keyword: "w", name: "위키백과", url: "https://ko.wikipedia.org/w/index.php?search={query}"),
        WebKeyword(keyword: "map", name: "지도", url: "https://map.naver.com/p/search/{query}"),
    ]

    /// 검색어를 넣은 주소. 주소가 올바르지 않으면 nil.
    public func url(for term: String) -> URL? {
        guard url.contains(Self.placeholder) else { return URL(string: url) }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) ?? term
        let filled = url.replacingOccurrences(of: Self.placeholder, with: encoded)
        guard let result = URL(string: filled), let scheme = result.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        return result
    }

    /// 키워드·주소가 쓸 만한지 (설정 화면 경고용).
    public var isValid: Bool {
        let k = keyword.trimmingCharacters(in: .whitespaces)
        return !k.isEmpty && !k.contains(where: \.isWhitespace) && url(for: "test") != nil
    }
}

/// "키워드 검색어" 꼴 해석 (순수 — 테스트 대상).
public enum WebKeywordParser {
    public struct Match: Equatable, Sendable {
        public let keyword: WebKeyword
        public let term: String
    }

    /// 첫 낱말이 키워드이고 뒤에 검색어가 있으면 그 키워드와 검색어.
    /// 한글 자판 상태로 친 키워드도 알아본다 ("ㅎ 날씨" → g, "ㅛㅅ 노래" → yt).
    public static func parse(_ input: String, keywords: [WebKeyword]) -> Match? {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard let space = text.firstIndex(where: \.isWhitespace) else { return nil }
        let head = String(text[..<space]).lowercased()
        let term = text[space...].trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return nil }
        let candidates = [head, Hangul.qwertyFromHangul(head).lowercased()]
        for candidate in candidates {
            if let keyword = keywords.first(where: { $0.keyword.trimmingCharacters(in: .whitespaces).lowercased() == candidate }) {
                return Match(keyword: keyword, term: term)
            }
        }
        return nil
    }

    /// 검색어 앞부분이 키워드와 맞는 것 (아직 검색어를 안 친 "g" 단계에서 키워드를 안내).
    public static func keywordHints(_ input: String, keywords: [WebKeyword]) -> [WebKeyword] {
        let text = input.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return [] }
        let english = Hangul.qwertyFromHangul(text).lowercased()
        return keywords.filter {
            let k = $0.keyword.lowercased()
            return k == text || k == english
        }
    }
}
