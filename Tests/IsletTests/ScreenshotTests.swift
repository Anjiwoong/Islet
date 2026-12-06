import XCTest
@testable import IsletCore
@testable import Island

@MainActor
final class ScreenshotTests: XCTestCase {
    let home = URL(fileURLWithPath: "/Users/tester")

    func testLocationResolution() {
        XCTAssertEqual(ScreenshotStore.resolveLocation(nil, home: home).path, "/Users/tester/Desktop")
        XCTAssertEqual(ScreenshotStore.resolveLocation("  ", home: home).path, "/Users/tester/Desktop")
        XCTAssertEqual(ScreenshotStore.resolveLocation("~/Pictures/Shots", home: home, exists: { _ in true }).path, "/Users/tester/Pictures/Shots")
        XCTAssertEqual(ScreenshotStore.resolveLocation("/Volumes/X/caps/", home: home, exists: { _ in true }).path, "/Volumes/X/caps")
        // 없는 폴더면 바탕화면
        XCTAssertEqual(ScreenshotStore.resolveLocation("/nope", home: home, exists: { _ in false }).path, "/Users/tester/Desktop")
    }

    func testScreenshotDetection() {
        let desk = home.appendingPathComponent("Desktop")
        XCTAssertTrue(ScreenshotStore.isScreenshot(desk.appendingPathComponent("스크린샷 2026-12-02 오후 3.24.10.png"), hasCaptureFlag: false))
        XCTAssertTrue(ScreenshotStore.isScreenshot(desk.appendingPathComponent("Screenshot 2026-12-02 at 15.24.10.png"), hasCaptureFlag: false))
        XCTAssertTrue(ScreenshotStore.isScreenshot(desk.appendingPathComponent("my capture.jpg"), hasCaptureFlag: true))
        XCTAssertFalse(ScreenshotStore.isScreenshot(desk.appendingPathComponent("회의록.png"), hasCaptureFlag: false))
        XCTAssertFalse(ScreenshotStore.isScreenshot(desk.appendingPathComponent(".스크린샷 2026-12-02.png"), hasCaptureFlag: true))
        XCTAssertFalse(ScreenshotStore.isScreenshot(desk.appendingPathComponent("스크린샷 2026-12-02.mov"), hasCaptureFlag: true))
    }

    func testInsertKeepsNewestFirstAndLimitAndNotifies() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("islet-shots-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let suite = "islet.test.shots.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ScreenshotStore(defaults: defaults, key: "k")
        store.limit = 2
        var notified: [String] = []
        store.onNewShot = { notified.append($0.url.lastPathComponent) }
        for name in ["a.png", "b.png", "c.png"] {
            let url = dir.appendingPathComponent(name)
            FileManager.default.createFile(atPath: url.path, contents: Data([1]))
            store.insert(.init(path: url.path, date: Date()))
        }
        XCTAssertEqual(store.shots.map(\.url.lastPathComponent), ["c.png", "b.png"])
        XCTAssertEqual(notified, ["a.png", "b.png", "c.png"])
        // 다시 읽으면 남은 파일만
        try FileManager.default.removeItem(at: dir.appendingPathComponent("b.png"))
        let reloaded = ScreenshotStore(defaults: defaults, key: "k")
        XCTAssertEqual(reloaded.shots.map(\.url.lastPathComponent), ["c.png"])
    }

    func testScreenshotsTabAppearsOnlyWithShotsAndLayoutNormalizes() throws {
        let layout = QuickLayoutStore(defaults: UserDefaults(suiteName: "islet.test.layout.\(UUID().uuidString)")!)
        XCTAssertTrue(layout.values.islandTabs.isEnabled(.screenshots))
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                                      menuBarHeight: 32, placement: .overMenuBar)
        let model = IslandViewModel(geometry: geometry, nowPlaying: NowPlayingCenter(), shelf: ShelfStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)), layout: layout)
        XCTAssertFalse(model.tabs.contains(.screenshots))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("스크린샷 \(UUID().uuidString).png")
        FileManager.default.createFile(atPath: file.path, contents: Data([1]))
        defer { try? FileManager.default.removeItem(at: file) }
        model.screenshots.insert(.init(path: file.path, date: Date()), notify: false)
        XCTAssertTrue(model.tabs.contains(.screenshots))
        model.screenshotsEnabled = false
        XCTAssertFalse(model.tabs.contains(.screenshots))

        // 예전 저장값(스크린샷 탭 없음)도 새 탭이 기본값대로 붙는다.
        let old = LayoutList<IslandTabKind>([.init(id: .tools, enabled: true), .init(id: .music, enabled: false)])
        let normalized = old.normalized(candidates: IslandTabKind.allCases, defaults: QuickLayoutStore.Values.defaults.islandTabs)
        XCTAssertEqual(normalized.entries.map(\.id), [.tools, .music, .shelf, .screenshots, .downloads, .alerts, .system])
        XCTAssertTrue(normalized.isEnabled(.screenshots))
    }

    func testScreenshotWingIsWiderThanIcon() {
        let event = IsletEvent(kind: .screenshot, symbol: "camera", title: "스크린샷", detail: "눌러서 보기", imagePath: "/tmp/x.png")
        XCTAssertEqual(IslandNotice.iconWidth(for: event, size: 22), 35)
        XCTAssertEqual(IslandNotice.iconWidth(for: IsletEvent(kind: .general, symbol: "a", title: "b"), size: 22), 22)
        guard case .notification(let l1, _) = IslandNotice.wingMode(for: event, collapsedHeight: 32),
              case .notification(let l2, _) = IslandNotice.wingMode(for: IsletEvent(kind: .general, symbol: "a", title: "스크린샷", detail: "x"), collapsedHeight: 32)
        else { return XCTFail() }
        XCTAssertGreaterThan(l1, l2)
    }

    func testHexParsing() {
        XCTAssertEqual(RGBHex.parse("#FF8000")?.r, 1)
        XCTAssertEqual(RGBHex.parse("ff8000")!.g, 128.0 / 255, accuracy: 0.0001)
        XCTAssertNil(RGBHex.parse("#GG0000"))
        XCTAssertNil(RGBHex.parse("#FFF"))
    }
}
