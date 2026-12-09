import Foundation
import IsletCore

/// 검색창에서 고른 결과의 기록 (자주 쓰는 순 학습). 이 Mac 에만 저장하고 설정에서 지울 수 있다.
///
/// "이 검색어로 이 항목을 몇 번, 마지막으로 언제 골랐는지" 를 모아 같은(또는 비슷하게 시작하는) 검색어에서 위로 올린다.
public struct SearchUsage: Codable, Equatable, Sendable {
    public struct Record: Codable, Equatable, Sendable {
        public var count: Int
        public var lastUsed: Date
    }

    /// 정리한 검색어 → 항목 키 → 기록.
    public private(set) var byQuery: [String: [String: Record]] = [:]
    /// 항목 키 → 전체 기록 (검색어 없이 열었을 때 '자주 쓰는 항목').
    public private(set) var byItem: [String: Record] = [:]

    /// 기록할 검색어 수 한도 (오래된 것부터 버린다).
    static let maxQueries = 400

    public init() {}

    public var isEmpty: Bool { byItem.isEmpty }

    static func key(_ query: String) -> String {
        SearchMatcher.normalize(query)
    }

    public mutating func record(query: String, item: String, at date: Date = Date()) {
        let q = Self.key(query)
        if !q.isEmpty {
            var entry = byQuery[q, default: [:]][item] ?? Record(count: 0, lastUsed: date)
            entry.count += 1
            entry.lastUsed = date
            byQuery[q, default: [:]][item] = entry
        }
        var total = byItem[item] ?? Record(count: 0, lastUsed: date)
        total.count += 1
        total.lastUsed = date
        byItem[item] = total
        trim()
    }

    /// 항목 하나의 기록을 모두 지운다 (사라진 파일 등).
    public mutating func forget(item: String) {
        byItem[item] = nil
        for q in Array(byQuery.keys) {
            byQuery[q]?[item] = nil
            if byQuery[q]?.isEmpty == true { byQuery[q] = nil }
        }
    }

    /// 순위에 더할 점수 (순수 — 테스트 대상).
    /// - 같은 검색어로 고른 적: 한 번에 120, 최대 480
    /// - 지금 검색어로 시작하는(또는 지금 검색어가 그것으로 시작하는) 검색어로 고른 적: 한 번에 40, 최대 200
    /// - 검색어와 상관없이 자주 고른 항목: 한 번에 4, 최대 60
    /// 오래 안 쓴 기록은 반감기 30일로 줄여 셈한다.
    public func boost(for item: String, query: String, now: Date = Date()) -> Int {
        let q = Self.key(query)
        var score = 0.0
        if !q.isEmpty {
            for (stored, items) in byQuery {
                guard let record = items[item] else { continue }
                let weight = Self.decay(record, now: now)
                if stored == q {
                    score += min(Double(record.count) * weight * 120, 480)
                } else if stored.hasPrefix(q) || q.hasPrefix(stored) {
                    score += min(Double(record.count) * weight * 40, 200)
                }
            }
        }
        if let total = byItem[item] {
            score += min(Double(total.count) * Self.decay(total, now: now) * 4, 60)
        }
        return Int(score.rounded())
    }

    /// 검색어 없이 열었을 때 보여 줄 항목 키 (자주·최근 쓴 순).
    public func frequentItems(limit: Int, now: Date = Date()) -> [String] {
        // 타입을 적어 둔다: 한 식으로 묶으면 CI 의 Swift 컴파일러가 타입 추론 시간 초과로 실패한다.
        let scored: [(key: String, score: Double)] = byItem.map { entry in
            (key: entry.key, score: Double(entry.value.count) * Self.decay(entry.value, now: now))
        }
        let ordered = scored.sorted { a, b in a.score != b.score ? a.score > b.score : a.key < b.key }
        return ordered.prefix(limit).map { $0.key }
    }

    static func decay(_ record: Record, now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(record.lastUsed)) / 86_400
        return pow(0.5, days / 30)
    }

    private mutating func trim() {
        guard byQuery.count > Self.maxQueries else { return }
        let ordered = byQuery.map { ($0.key, $0.value.values.map(\.lastUsed).max() ?? .distantPast) }.sorted { $0.1 < $1.1 }
        for (key, _) in ordered.prefix(byQuery.count - Self.maxQueries) { byQuery[key] = nil }
    }
}

/// 학습 기록을 ~/Library/Application Support/Islet/search-usage.json 에 (본인만 읽기) 저장한다.
@MainActor
public final class SearchUsageStore: ObservableObject {
    @Published public private(set) var usage: SearchUsage
    private let url: URL?

    public init(directory: URL? = PrivateStorage.baseDirectory) {
        url = directory?.appendingPathComponent("search-usage.json")
        if let url, let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(SearchUsage.self, from: data) {
            usage = decoded
        } else {
            usage = SearchUsage()
        }
    }

    public func record(query: String, item: String) {
        usage.record(query: query, item: item)
        save()
    }

    public func forget(item: String) {
        usage.forget(item: item)
        save()
    }

    public func clear() {
        usage = SearchUsage()
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    private func save() {
        guard let url, let data = try? JSONEncoder().encode(usage) else { return }
        do {
            try PrivateStorage.prepareDirectory(url.deletingLastPathComponent())
            try PrivateStorage.write(data, to: url)
        } catch {
            IsletLog.search.error("검색 기록 저장 실패: \(error.localizedDescription, privacy: .public)")
        }
    }
}
