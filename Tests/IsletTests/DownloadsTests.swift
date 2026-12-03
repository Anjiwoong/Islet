import XCTest
@testable import IsletCore
@testable import Island

final class DownloadsTests: XCTestCase {
    func testFolderSnapshotReportsOnlyNewNames() {
        var snapshot = FolderSnapshot(names: ["a.txt", "b.png"])
        XCTAssertEqual(snapshot.update(names: ["a.txt", "b.png", "d.zip", "c.pdf"]), ["c.pdf", "d.zip"])
        XCTAssertEqual(snapshot.update(names: ["a.txt", "c.pdf", "d.zip"]), [])
        // 지워졌다가 다시 생기면 새것
        XCTAssertEqual(snapshot.update(names: ["a.txt", "b.png", "c.pdf", "d.zip"]), ["b.png"])
        // 나중에 다시 볼 이름
        snapshot.forget(["c.pdf"])
        XCTAssertEqual(snapshot.update(names: ["a.txt", "b.png", "c.pdf", "d.zip"]), ["c.pdf"])
    }

    private func classify(_ fresh: [String], all: [String]? = nil, sizes: [String: Int] = [:], old: Set<String> = []) -> DownloadArrivals.Result {
        DownloadArrivals.classify(fresh: fresh, all: Set(all ?? fresh), size: { sizes[$0] ?? 100 }, isRecent: { !old.contains($0) })
    }

    func testPartialFilesAreIgnoredUntilFinished() {
        XCTAssertTrue(DownloadArrivals.isPartial("movie.mp4.crdownload"))
        XCTAssertTrue(DownloadArrivals.isPartial("app.dmg.download"))
        XCTAssertTrue(DownloadArrivals.isPartial("song.mp3.part"))
        XCTAssertFalse(DownloadArrivals.isPartial("report.pdf"))
        // 임시 파일·숨김 파일은 알리지 않음
        XCTAssertEqual(classify(["Unconfirmed 1.crdownload", ".DS_Store", "a.dmg.download"]), .init())
        // 이름을 먼저 만들어 두고 .part 에 받는 경우: 다 받을 때까지 기다림
        XCTAssertEqual(classify(["song.mp3", "song.mp3.part"]), .init(ready: [], pending: ["song.mp3"]))
        // 0바이트도 아직 받는 중
        XCTAssertEqual(classify(["empty.zip"], sizes: ["empty.zip": 0]), .init(ready: [], pending: ["empty.zip"]))
        // 다 받으면 알림
        XCTAssertEqual(classify(["song.mp3"]), .init(ready: ["song.mp3"], pending: []))
    }

    func testBatchAndOldFiles() {
        // 압축을 풀어 여러 개가 한꺼번에: 한 번에 묶음
        let result = classify(["a.txt", "b.txt", "c.txt"])
        XCTAssertEqual(result.ready, ["a.txt", "b.txt", "c.txt"])
        XCTAssertEqual(DownloadArrivals.summary(result.ready), "a.txt 외 2개")
        XCTAssertEqual(DownloadArrivals.summary(["a.txt"]), "a.txt")
        // 옛 파일·읽을 수 없는 파일은 건너뜀
        XCTAssertEqual(classify(["old.pdf", "new.pdf"], old: ["old.pdf"]).ready, ["new.pdf"])
        XCTAssertEqual(DownloadArrivals.classify(fresh: ["x"], all: ["x"], size: { _ in nil }, isRecent: { _ in true }), .init())
        XCTAssertTrue(DownloadArrivals.isRecent(Date(), now: Date()))
        XCTAssertFalse(DownloadArrivals.isRecent(Date().addingTimeInterval(-600), now: Date()))
        XCTAssertFalse(DownloadArrivals.isRecent(nil, now: Date()))
    }

    @MainActor
    func testStoreKeepsRecentAndNotifies() {
        let store = DownloadsStore(defaults: nil)
        store.limit = 2
        var batches: [[String]] = []
        store.onArrivals = { batches.append($0.map(\.name)) }
        store.insert([.init(path: "/tmp/a", date: Date()), .init(path: "/tmp/b", date: Date())])
        store.insert([.init(path: "/tmp/c", date: Date())])
        XCTAssertEqual(batches, [["a", "b"], ["c"]])
        XCTAssertEqual(store.items.map(\.name), ["c", "a"])
    }

    func testEventOpensTab() {
        XCTAssertEqual(IslandTab.forEvent(.download), .downloads)
        XCTAssertEqual(IslandTab.forEvent(.screenshot), .screenshots)
        XCTAssertNil(IslandTab.forEvent(.volume))
        XCTAssertTrue(IslandTabKind.downloads.isConditional)
        XCTAssertFalse(IslandSettings.Values().downloadsEnabled)
    }
}
