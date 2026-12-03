import XCTest
@testable import IsletCore

@MainActor
final class QuickLayoutTests: XCTestCase {
    private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "QuickLayoutTests-\(UUID().uuidString)")! }

    func testDefaultsKeepOnlyFrequentTools() {
        let store = QuickLayoutStore(defaults: freshDefaults())
        XCTAssertEqual(store.values.notchTiles.enabledIDs, [.keepAwake, .clipboard, .keyboardClean])
        XCTAssertEqual(store.values.panelTiles.enabledIDs, [.keepAwake, .clipboard, .shelf, .keyboardClean])
        XCTAssertEqual(store.values.islandTabs.enabledIDs, [.music, .tools, .shelf, .screenshots, .downloads, .alerts])
        // 입력기·앱 삭제는 기본에서 빠지지만 목록에는 있어 켤 수 있다.
        XCTAssertFalse(store.values.notchTiles.isEnabled(.inputSource))
        XCTAssertTrue(store.values.panelTiles.entries.map(\.id).contains(.uninstaller))
        // 보관함은 아일랜드에 따로 탭이 있으므로 노치 도구 타일 후보에서 빠진다.
        XCTAssertFalse(QuickTile.notchCandidates.contains(.shelf))
    }

    func testToggleMovePersistAndReset() {
        let defaults = freshDefaults()
        let store = QuickLayoutStore(defaults: defaults)
        store.values.panelTiles.setEnabled(true, .inputSource)
        store.values.panelTiles.move(.inputSource, to: .keepAwake)
        store.values.islandTabs.move(.shelf, to: .music)
        let reloaded = QuickLayoutStore(defaults: defaults) // 재시작
        XCTAssertEqual(reloaded.values.panelTiles.enabledIDs.first, .inputSource)
        XCTAssertEqual(reloaded.values.islandTabs.enabledIDs, [.shelf, .music, .tools, .screenshots, .downloads, .alerts])
        reloaded.resetPanel()
        reloaded.resetNotch()
        XCTAssertEqual(reloaded.values, QuickLayoutStore.Values.defaults)
    }

    func testAtLeastOneIslandTabStaysOn() {
        let store = QuickLayoutStore(defaults: freshDefaults())
        store.setTab(.music, enabled: false)
        store.setTab(.shelf, enabled: false)
        store.setTab(.screenshots, enabled: false)
        store.setTab(.alerts, enabled: false)
        store.setTab(.downloads, enabled: false)
        store.setTab(.tools, enabled: false) // 늘 보이는 탭의 마지막 하나는 끌 수 없다
        XCTAssertEqual(store.values.islandTabs.enabledIDs, [.tools])
        // 있을 때만 보이는 탭(스크린샷)은 켜 있어도 '하나 이상'으로 치지 않는다.
        store.setTab(.screenshots, enabled: true)
        store.setTab(.tools, enabled: false)
        XCTAssertTrue(store.values.islandTabs.isEnabled(.tools))
    }

    func testNormalizeDropsUnknownAndAppendsNew() {
        let stored = LayoutList<QuickTile>([.init(id: .clipboard, enabled: true), .init(id: .clipboard, enabled: false),
                                            .init(id: .shelf, enabled: true)])
        let normalized = stored.normalized(candidates: QuickTile.notchCandidates, defaults: QuickLayoutStore.Values.defaults.notchTiles)
        XCTAssertEqual(normalized.entries.first?.id, .clipboard) // 사용자 순서 유지, 중복 제거
        XCTAssertFalse(normalized.entries.map(\.id).contains(.shelf)) // 후보가 아닌 것은 버림
        XCTAssertEqual(normalized.entries.count, QuickTile.notchCandidates.count)
        XCTAssertTrue(normalized.isEnabled(.keepAwake)) // 새로 붙는 항목은 기본값대로
        XCTAssertFalse(normalized.isEnabled(.uninstaller))
    }

    func testMoveFromOffsets() {
        var list = LayoutList<IslandTabKind>([.init(id: .music, enabled: true), .init(id: .tools, enabled: true), .init(id: .shelf, enabled: true)])
        list.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(list.entries.map(\.id), [.tools, .shelf, .music])
    }

    func testGrouping() {
        XCTAssertEqual(QuickTileGrouping.panelRows([.keepAwake, .clipboard, .shelf, .keyboardClean]),
                       [.wide(.keepAwake), .pair([.clipboard, .shelf]), .pair([.keyboardClean])])
        XCTAssertEqual(QuickTileGrouping.panelRows([.clipboard, .keepAwake, .shelf]),
                       [.pair([.clipboard]), .wide(.keepAwake), .pair([.shelf])])
        XCTAssertEqual(QuickTileGrouping.notchSegments([.keepAwake, .clipboard, .keyboardClean]),
                       [.card, .column([.clipboard, .keyboardClean])])
        XCTAssertEqual(QuickTileGrouping.notchSegments([.clipboard, .inputSource, .settings, .keepAwake]),
                       [.column([.clipboard, .inputSource]), .column([.settings]), .card])
    }
}
