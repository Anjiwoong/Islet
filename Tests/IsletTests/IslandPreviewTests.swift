import XCTest
@testable import Island
@testable import IsletCore

@MainActor
final class IslandPreviewTests: XCTestCase {
    func testChoicesFollowEnabledTabs() {
        XCTAssertEqual(IslandPreviewState.choices(tabs: [.music, .tools, .shelf, .alerts]),
                       [.collapsed, .notification, .tab(.music), .tab(.tools), .tab(.shelf), .tab(.alerts)])
        XCTAssertEqual(IslandPreviewState.choices(tabs: [.tools]).map(\.title), ["접힘", "이벤트", "도구"])
    }

    func testResolvedFallsBackWhenTabTurnedOff() {
        let choices = IslandPreviewState.choices(tabs: [.tools, .music])
        XCTAssertEqual(IslandPreviewState.tab(.shelf).resolved(in: choices), .tab(.tools))
        XCTAssertEqual(IslandPreviewState.collapsed.resolved(in: choices), .collapsed)
        XCTAssertEqual(IslandPreviewState.tab(.music).resolved(in: choices), .tab(.music))
    }

    /// 미리보기가 쓰는 뷰 모델은 노치 구성(탭 켜기·순서)을 바로 따른다.
    func testPreviewModelTracksLayoutLive() {
        let layout = QuickLayoutStore(defaults: UserDefaults(suiteName: "IslandPreviewTests-\(UUID().uuidString)")!)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("IslandPreviewTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = IslandViewModel(geometry: IslandLayoutPreview.geometry, nowPlaying: NowPlayingCenter(),
                                    shelf: ShelfStore(directory: dir), layout: layout)
        model.isPreview = true
        XCTAssertEqual(model.tabs, [.music, .tools, .shelf, .screenshots, .alerts])
        layout.values.islandTabs.move(.shelf, to: .music)
        layout.setTab(.music, enabled: false)
        layout.setTab(.alerts, enabled: false)
        XCTAssertEqual(model.tabs, [.shelf, .tools, .screenshots])
        model.tab = .music
        XCTAssertEqual(model.visibleTab, .shelf) // 꺼진 탭을 보고 있었으면 첫 탭
    }
}
