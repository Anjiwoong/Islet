import XCTest
@testable import Island

@MainActor
final class ShelfTests: XCTestCase {
    private var root: URL!
    private var storeDir: URL { root.appendingPathComponent("store") }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ShelfTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFile(_ name: String, _ text: String = "hello") throws -> URL {
        let url = root.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testReferenceKeepsOriginalAndSkipsDuplicates() throws {
        let a = try makeFile("a.txt"), b = try makeFile("b.txt")
        let shelf = ShelfStore(directory: storeDir)
        XCTAssertEqual(shelf.add([a, b], mode: .reference), 2)
        XCTAssertEqual(shelf.add([a], mode: .reference), 0) // 이미 보관 중
        XCTAssertEqual(shelf.items.map(\.name), ["b.txt", "a.txt"]) // 최근 것이 앞
        XCTAssertEqual(shelf.items.first?.path, b.standardizedFileURL.path) // 원본을 가리킴
        shelf.remove(shelf.items[0].id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path)) // 빼도 원본은 그대로
    }

    func testCopyModeStoresCopyAndDeletesOnlyCopy() throws {
        let a = try makeFile("report.pdf", "data")
        let shelf = ShelfStore(directory: storeDir)
        shelf.add([a], mode: .copy)
        let item = try XCTUnwrap(shelf.items.first)
        XCTAssertTrue(item.isCopy)
        XCTAssertNotEqual(item.path, a.path)
        XCTAssertTrue(item.path.hasPrefix(storeDir.path))
        XCTAssertEqual(try String(contentsOfFile: item.path, encoding: .utf8), "data")
        try FileManager.default.removeItem(at: a) // 원본을 지워도 복사본은 남는다
        shelf.refresh()
        XCTAssertEqual(shelf.items.count, 1)
        shelf.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: item.path))
        XCTAssertTrue(shelf.items.isEmpty)
    }

    func testPersistsAcrossRestart() throws {
        let a = try makeFile("keep.txt")
        ShelfStore(directory: storeDir).add([a], mode: .reference)
        let reloaded = ShelfStore(directory: storeDir)
        XCTAssertEqual(reloaded.items.map(\.name), ["keep.txt"])
    }

    func testRefreshDropsDeletedAndFollowsMovedOriginal() throws {
        let gone = try makeFile("gone.txt"), moved = try makeFile("moved.txt")
        let shelf = ShelfStore(directory: storeDir)
        shelf.add([gone, moved], mode: .reference)
        try FileManager.default.removeItem(at: gone)
        let sub = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let newPlace = sub.appendingPathComponent("moved.txt")
        try FileManager.default.moveItem(at: moved, to: newPlace)
        shelf.refresh()
        XCTAssertEqual(shelf.items.count, 1)
        XCTAssertEqual(URL(fileURLWithPath: shelf.items[0].path).resolvingSymlinksInPath().path, newPlace.resolvingSymlinksInPath().path)
    }

    func testIgnoresMissingAndNonFileURLs() {
        let shelf = ShelfStore(directory: storeDir)
        XCTAssertEqual(shelf.add([URL(string: "https://example.com")!, root.appendingPathComponent("nope")], mode: .reference), 0)
    }

    func testSettingsDecodeShelfDefaultsFromOldData() throws {
        let old = #"{"layoutVersion":3,"showMusic":false}"#.data(using: .utf8)!
        let values = try JSONDecoder().decode(IslandSettings.Values.self, from: old)
        XCTAssertTrue(values.shelfEnabled)
        XCTAssertEqual(values.shelfMode, .reference)
        XCTAssertFalse(values.showMusic)
    }

    func testShelfTabAndCollapsedBadge() {
        let shelf = ShelfStore(directory: storeDir)
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                                      menuBarHeight: 32, placement: .overMenuBar)
        let model = IslandViewModel(geometry: geometry, nowPlaying: NowPlayingCenter(), shelf: shelf)
        XCTAssertEqual(model.tabs, [.music, .tools, .shelf])
        XCTAssertFalse(model.hasCollapsedActivity)
        let file = try! makeFile("x.txt")
        shelf.add([file], mode: .reference)
        XCTAssertEqual(model.shelfCount, 1)
        XCTAssertTrue(model.hasCollapsedActivity) // 보관 중이면 접혀도 날개(개수 배지)
        model.shelfEnabled = false
        XCTAssertEqual(model.tabs, [.music, .tools])
        XCTAssertFalse(model.hasCollapsedActivity)
    }
}
