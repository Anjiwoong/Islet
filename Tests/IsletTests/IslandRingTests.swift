import XCTest
@testable import IsletCore
@testable import Island

@MainActor
final class IslandRingTests: XCTestCase {
    private func model(_ layout: QuickLayoutStore) -> IslandViewModel {
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                                      menuBarHeight: 32, placement: .overMenuBar)
        return IslandViewModel(geometry: geometry, nowPlaying: NowPlayingCenter(),
                               shelf: ShelfStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
                               layout: layout)
    }

    private func layout() -> QuickLayoutStore {
        QuickLayoutStore(defaults: UserDefaults(suiteName: "islet.test.ring.\(UUID().uuidString)")!)
    }

    func testSidesSplitPutsExtraOnLeft() {
        let split = IslandTabRingLayout.split([.music, .tools, .shelf, .screenshots, .alerts])
        XCTAssertEqual(split.left, [.music, .tools, .shelf])
        XCTAssertEqual(split.right, [.screenshots, .alerts])
        XCTAssertEqual(IslandTabRingLayout.split([.tools]).left, [.tools])
        XCTAssertTrue(IslandTabRingLayout.split([]).right.isEmpty)
    }

    func testAlertsButtonOnlyWithItemsAndFollowsLayoutOrder() {
        let store = layout()
        let m = model(store)
        XCTAssertEqual(m.tabs, [.music, .tools, .shelf])
        m.inbox.add(.init(appName: "a", appBundleIdentifier: nil, title: "t", subtitle: nil, body: nil))
        XCTAssertEqual(m.tabs, [.music, .tools, .shelf, .alerts])
        store.values.islandTabs.move(.alerts, to: .music)
        XCTAssertEqual(m.tabs, [.alerts, .music, .tools, .shelf])
        store.setTab(.alerts, enabled: false)
        XCTAssertFalse(m.tabs.contains(.alerts))
        // 미리보기는 담긴 것이 없어도 켠 버튼을 모두 보여 준다.
        let preview = model(layout())
        preview.isPreview = true
        XCTAssertEqual(preview.tabs, [.music, .tools, .shelf, .screenshots, .alerts])
    }

    func testInteractiveFrameIncludesRing() {
        let g = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                               menuBarHeight: 32, placement: .overMenuBar)
        let panel = g.frame(for: .expanded)
        let bottom = g.interactiveFrame(for: .expanded, placement: .bottom)
        XCTAssertEqual(bottom.minY, panel.minY - IslandGeometry.ringBand)
        XCTAssertEqual(bottom.width, panel.width)
        let sides = g.interactiveFrame(for: .expanded, placement: .sides)
        XCTAssertEqual(sides.width, panel.width + 2 * IslandGeometry.ringBand)
        XCTAssertEqual(sides.minY, panel.minY)
        XCTAssertEqual(g.interactiveFrame(for: .collapsed(hasActivity: false), placement: .bottom), g.frame(for: .collapsed(hasActivity: false)))
    }

    func testOldSavedLayoutWithoutPlacementKeepsTiles() throws {
        let json = #"{"notchTiles":{"entries":[{"id":"settings","enabled":true}]},"panelTiles":{"entries":[{"id":"clipboard","enabled":true}]},"islandTabs":{"entries":[{"id":"tools","enabled":true},{"id":"music","enabled":true}]}}"#
        let suite = "islet.test.layout-old.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(json.utf8), forKey: "layout.v1")
        let store = QuickLayoutStore(defaults: defaults)
        XCTAssertEqual(store.values.buttonPlacement, .bottom)
        XCTAssertEqual(store.values.notchTiles.enabledIDs.first, .settings)
        XCTAssertEqual(store.values.islandTabs.entries.prefix(2).map(\.id), [.tools, .music])
        store.values.buttonPlacement = .sides
        XCTAssertEqual(QuickLayoutStore(defaults: defaults).values.buttonPlacement, .sides)
    }
}
