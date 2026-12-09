import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Search


final class SearchUsageTests: XCTestCase {
    func testBoostForSameAndRelatedQueries() {
        var usage = SearchUsage()
        let now = Date()
        usage.record(query: "ka", item: "app:kakao", at: now)
        usage.record(query: "ka", item: "app:kakao", at: now)
        XCTAssertEqual(usage.boost(for: "app:kakao", query: "KA ", now: now), 240 + 8)
        // 검색어가 이어지면 (k → ka, kak → ka) 조금만
        XCTAssertEqual(usage.boost(for: "app:kakao", query: "k", now: now), 80 + 8)
        XCTAssertEqual(usage.boost(for: "app:kakao", query: "kak", now: now), 80 + 8)
        // 상관없는 검색어는 전체 횟수만
        XCTAssertEqual(usage.boost(for: "app:kakao", query: "zz", now: now), 8)
        XCTAssertEqual(usage.boost(for: "app:other", query: "ka", now: now), 0)
    }

    func testBoostIsCappedAndDecays() {
        var usage = SearchUsage()
        let start = Date(timeIntervalSince1970: 0)
        for _ in 0..<50 { usage.record(query: "s", item: "app:s", at: start) }
        XCTAssertEqual(usage.boost(for: "app:s", query: "s", now: start), 480 + 60)
        // 30일 뒤에는 반으로 (상한에 걸려 있던 것은 상한 그대로일 수 있으니 횟수를 적게)
        var few = SearchUsage()
        few.record(query: "s", item: "x", at: start)
        let later = start.addingTimeInterval(30 * 86_400)
        XCTAssertEqual(few.boost(for: "x", query: "s", now: later), 60 + 2)
    }

    func testFrequentItemsAndForget() {
        var usage = SearchUsage()
        let now = Date()
        usage.record(query: "a", item: "one", at: now)
        usage.record(query: "b", item: "two", at: now)
        usage.record(query: "c", item: "two", at: now)
        XCTAssertEqual(usage.frequentItems(limit: 5, now: now), ["two", "one"])
        usage.forget(item: "two")
        XCTAssertEqual(usage.frequentItems(limit: 5, now: now), ["one"])
        XCTAssertNil(usage.byQuery["b"])
    }

    func testEmptyQueryOnlyCountsTotal() {
        var usage = SearchUsage()
        usage.record(query: "  ", item: "one")
        XCTAssertTrue(usage.byQuery.isEmpty)
        XCTAssertEqual(usage.byItem["one"]?.count, 1)
    }

    @MainActor
    func testStorePersistsAndClears() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("islet-search-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SearchUsageStore(directory: dir)
        store.record(query: "ka", item: "app:kakao")
        XCTAssertEqual(SearchUsageStore(directory: dir).usage.byItem["app:kakao"]?.count, 1)
        let attributes = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("search-usage.json").path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        store.clear()
        XCTAssertTrue(SearchUsageStore(directory: dir).usage.isEmpty)
    }
}

final class SearchRankerTests: XCTestCase {
    func testLearningLiftsChosenItem() {
        var usage = SearchUsage()
        // "c" 로 계산기(Calculator)를 여러 번 골랐다
        for _ in 0..<3 { usage.record(query: "c", item: "app:calc") }
        let calendar = SearchRanker.score(query: "c", names: ["Calendar"], kind: .app, key: "app:cal", usage: usage)!
        let calculator = SearchRanker.score(query: "c", names: ["Calculator"], kind: .app, key: "app:calc", usage: usage)!
        XCTAssertGreaterThan(calculator, calendar)
        // 학습이 없으면 짧은 이름(Calendar)이 위
        XCTAssertGreaterThan(SearchRanker.score(query: "c", names: ["Calendar"], kind: .app, key: "app:cal", usage: nil)!,
                             SearchRanker.score(query: "c", names: ["Calculator"], kind: .app, key: "app:calc", usage: nil)!)
        // 이름이 안 맞으면 학습 기록이 있어도 나오지 않는다
        XCTAssertNil(SearchRanker.score(query: "zzz", names: ["Calculator"], kind: .app, key: "app:calc", usage: usage))
    }

    func testAppsBeforeFilesWithSameName() {
        let app = SearchRanker.score(query: "notes", names: ["Notes"], kind: .app, key: "a", usage: nil)!
        let file = SearchRanker.score(query: "notes", names: ["Notes"], kind: .file, key: "f", usage: nil)!
        XCTAssertGreaterThan(app, file)
    }

    func testSortAndDeduplicate() {
        func item(_ id: String, _ score: Int) -> SearchItem {
            SearchItem(id: id, kind: .app, title: id, subtitle: "", icon: .symbol("app", .gray), action: .copy(id), score: score)
        }
        let sorted = SearchRanker.sorted([item("a", 1), item("b", 5), item("c", 5), item("d", 3)])
        XCTAssertEqual(sorted.map(\.id), ["b", "c", "d", "a"])
        let unique = SearchRanker.deduplicated([item("a", 1), item("b", 2), item("a", 9)])
        XCTAssertEqual(unique.map(\.id), ["a", "b"])
        XCTAssertEqual(unique.first?.score, 9)
    }
}
