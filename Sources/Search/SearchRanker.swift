import Foundation

/// 결과 순위 (순수 — 테스트 대상): 이름 맞춤 점수 + 종류 점수 + 학습 점수.
public enum SearchRanker {
    /// 한 항목의 점수. 이름이 맞지 않으면 nil (학습 기록이 있어도 맞지 않는 항목은 올리지 않는다).
    public static func score(query: String, names: [String], kind: SearchItem.Kind, key: String, usage: SearchUsage?,
                             now: Date = Date()) -> Int? {
        guard let match = SearchMatcher.score(query: query, names: names) else { return nil }
        return match + kind.bias + (usage?.boost(for: key, query: query, now: now) ?? 0)
    }

    /// 점수 높은 순, 같으면 원래 순서 (정렬이 흔들리지 않게).
    public static func sorted(_ items: [SearchItem]) -> [SearchItem] {
        items.enumerated().sorted { a, b in
            a.element.score != b.element.score ? a.element.score > b.element.score : a.offset < b.offset
        }.map(\.element)
    }

    /// 같은 키가 여러 번 나오면 점수가 높은 것만 (같은 앱이 앱 목록과 파일 검색에 함께 잡힌 경우 등).
    public static func deduplicated(_ items: [SearchItem]) -> [SearchItem] {
        var best: [String: SearchItem] = [:]
        var order: [String] = []
        for item in items {
            if let current = best[item.id] {
                if item.score > current.score { best[item.id] = item }
            } else {
                best[item.id] = item
                order.append(item.id)
            }
        }
        return order.compactMap { best[$0] }
    }
}
