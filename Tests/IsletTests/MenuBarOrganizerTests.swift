import XCTest
@testable import IsletCore

final class MenuBarOrganizerTests: XCTestCase {
    func testCollapseOnlyWhenSeparatorLeftOfToggle() {
        XCTAssertTrue(MenuBarOrganizerRules.canCollapse(separatorMinX: 900, toggleMinX: 930))
        XCTAssertFalse(MenuBarOrganizerRules.canCollapse(separatorMinX: 960, toggleMinX: 930))
        XCTAssertFalse(MenuBarOrganizerRules.canCollapse(separatorMinX: nil, toggleMinX: 930))
    }

    func testHiddenZoneIsLeftOfSeparator() {
        XCTAssertTrue(MenuBarOrganizerRules.isHidden(iconMidX: 850, separatorMinX: 900))
        XCTAssertFalse(MenuBarOrganizerRules.isHidden(iconMidX: 950, separatorMinX: 900))
    }

    func testFittedLengthFillsUpToAppMenusOrNotch() {
        // 앱 메뉴가 -2400 까지, 구분선 오른쪽 끝 -700 → 1694
        let limit = MenuBarOrganizerRules.leftLimit(screenMinX: -3200, appMenusMaxX: -2400, notchMaxX: nil)
        XCTAssertEqual(limit, -2400)
        XCTAssertEqual(MenuBarOrganizerRules.fittedLength(separatorMaxX: -700, leftLimit: limit), 1694)
        // 노치 화면: 노치 오른쪽이 더 오른쪽이면 그쪽이 한계
        XCTAssertEqual(MenuBarOrganizerRules.leftLimit(screenMinX: 0, appMenusMaxX: 500, notchMaxX: 850), 850)
        // 자리가 없으면 원래 길이
        XCTAssertEqual(MenuBarOrganizerRules.fittedLength(separatorMaxX: 100, leftLimit: 98), MenuBarOrganizerRules.separatorLength)
    }

    func testNotchOverflow() {
        XCTAssertEqual(MenuBarOrganizerRules.overflow(iconWidths: [30, 30, 30], spacing: 5, available: 200), 0)
        XCTAssertEqual(MenuBarOrganizerRules.overflow(iconWidths: [30, 30, 30], spacing: 5, available: 80), 20)
        XCTAssertEqual(MenuBarOrganizerRules.overflow(iconWidths: [], available: 10), 0)
    }

    // MARK: 노치·아일랜드에 가려지는 구간

    /// 15인치 MacBook Air: 1470pt 폭, 노치 179pt (645.5...824.5). 접힌 아일랜드 646...825, 재생 중 날개 610...861.
    let airIsland = IslandMenuBarFootprint(resting: 646...825, withWings: 610...861, wingsShown: true)

    func testNotchWithoutIsland() {
        let area = MenuBarIconArea(screenMinX: 0, screenMaxX: 1470, notchMaxX: 824.5, island: nil)
        XCTAssertEqual(area.blockedSpan(wings: true), 0...824.5)
        XCTAssertEqual(area.rightGroupMinX(wings: false), 824.5)
        XCTAssertEqual(area.rightGroupMinX(wings: true), 824.5)
        XCTAssertEqual(area.rightWingLoss, 0)
        XCTAssertEqual(area.coverage(minX: 830, maxX: 852), .clear)
        XCTAssertEqual(area.coverage(minX: 800, maxX: 822), .always)
        XCTAssertEqual(area.coverage(minX: 100, maxX: 122), .always)   // 노치 왼쪽은 아예 놓이지 않음
    }

    func testNotchWithWings() {
        let area = MenuBarIconArea(screenMinX: 0, screenMaxX: 1470, notchMaxX: 824.5, island: airIsland)
        XCTAssertEqual(area.rightGroupMinX(wings: false), 825)
        XCTAssertEqual(area.rightGroupMinX(wings: true), 861)
        XCTAssertEqual(area.rightWingLoss, 36)
        XCTAssertEqual(area.coverage(minX: 826, maxX: 848), .whileWings)
        XCTAssertEqual(area.coverage(minX: 859, maxX: 881), .whileWings)  // 2pt 걸침
        XCTAssertEqual(area.coverage(minX: 860, maxX: 882), .clear)       // 1pt 는 반올림 오차로 본다
        XCTAssertEqual(area.coverage(minX: 870, maxX: 892), .clear)
        XCTAssertEqual(area.coverage(minX: 810, maxX: 832), .always)
        XCTAssertEqual(area.wingCoveredCount([826...848, 852...874, 878...900, 800...822]), 2)
        // 날개를 접어 둔 지금도 '날개를 펴면 가려질' 아이콘은 같다 (아이콘 위치는 날개와 상관없음)
        var resting = area
        resting.island?.wingsShown = false
        XCTAssertEqual(resting.wingCoveredCount([826...848, 852...874, 878...900]), 2)
    }

    func testNoNotchIslandBelowMenuBar() {
        // 노치 없는 화면 + 메뉴바 아래 알약(또는 아일랜드 꺼짐): 가려지는 곳 없음
        let area = MenuBarIconArea(screenMinX: 0, screenMaxX: 1920, notchMaxX: nil, island: nil)
        XCTAssertNil(area.blockedSpan(wings: true))
        XCTAssertEqual(area.rightGroupMinX(wings: true), 0)
        XCTAssertEqual(area.coverage(minX: 950, maxX: 972), .clear)
        XCTAssertEqual(area.alwaysCoveredWidth(iconWidths: Array(repeating: 30, count: 80)), 0)
    }

    func testExternalMonitorIslandOverMenuBar() {
        // 오른쪽 2560pt 외장 모니터, 메뉴바에 겹친 가상 노치 190 (가운데 2750), 날개 29씩
        let island = IslandMenuBarFootprint(resting: 2655...2845, withWings: 2626...2874, wingsShown: false)
        let area = MenuBarIconArea(screenMinX: 1470, screenMaxX: 4030, notchMaxX: nil, island: island)
        XCTAssertEqual(area.blockedSpan(wings: false), 2655...2845)
        XCTAssertEqual(area.rightGroupMinX(wings: true), 2874)
        XCTAssertEqual(area.rightWingLoss, 29)
        XCTAssertEqual(area.coverage(minX: 2500, maxX: 2522), .clear)       // 아일랜드 왼쪽은 다시 보임
        XCTAssertEqual(area.coverage(minX: 2700, maxX: 2722), .always)
        XCTAssertEqual(area.coverage(minX: 2860, maxX: 2882), .whileWings)
        XCTAssertEqual(area.coverage(minX: 2630, maxX: 2652), .whileWings)  // 왼쪽 날개
        // 넘친 폭은 아일랜드 폭(190)까지만 가려진다
        XCTAssertEqual(area.alwaysCoveredWidth(iconWidths: Array(repeating: 30, count: 60)), 190)
        XCTAssertEqual(area.alwaysCoveredWidth(iconWidths: [30, 30]), 0)
    }

    func testNotchAlwaysCoveredWidth() {
        let area = MenuBarIconArea(screenMinX: 0, screenMaxX: 1470, notchMaxX: 824.5, island: airIsland)
        // 오른쪽 자리 1470 - 120 - 825 = 525 → 30pt 아이콘 16개(30*16 + 4*15 = 540)는 15pt 넘침 → 1개
        XCTAssertEqual(area.alwaysCoveredWidth(iconWidths: Array(repeating: 30, count: 16)), 15)
        XCTAssertEqual(MenuBarOrganizerRules.estimatedIconCount(overflow: 15), 1)
        XCTAssertEqual(MenuBarOrganizerRules.estimatedIconCount(overflow: 0), 0)
        XCTAssertEqual(MenuBarOrganizerRules.estimatedIconCount(overflow: 61), 3)
    }

    func testFootprintWings() {
        XCTAssertEqual(airIsland.leftWing, 36)
        XCTAssertEqual(airIsland.rightWing, 36)
        XCTAssertEqual(airIsland.current, 610...861)
        var resting = airIsland
        resting.wingsShown = false
        XCTAssertEqual(resting.current, 646...825)
    }

    func testCoverageNote() {
        XCTAssertNil(MenuBarOrganizerRules.coverageNote(notchCount: 0, wingCount: 0, wingsShown: true))
        let later = MenuBarOrganizerRules.coverageNote(notchCount: 0, wingCount: 2, wingsShown: false)
        XCTAssertEqual(later, "노래가 재생되는 동안에는 노치 옆 아일랜드 날개에 아이콘 2개가 더 가려질 수 있습니다. 덜 쓰는 아이콘을 구분선 왼쪽으로 옮겨 보세요.")
        let now = MenuBarOrganizerRules.coverageNote(notchCount: 1, wingCount: 1, wingsShown: true)
        XCTAssertEqual(now, "아이콘 약 1개가 노치에 가려질 수 있습니다. 지금 노치 옆 아일랜드 날개에 아이콘 1개가 가려져 있습니다. 덜 쓰는 아이콘을 구분선 왼쪽으로 옮겨 보세요.")
        let external = MenuBarOrganizerRules.coverageNote(notchCount: 2, wingCount: 0, wingsShown: false, hasNotch: false)
        XCTAssertEqual(external, "아이콘 약 2개가 메뉴바 가운데 아일랜드에 가려질 수 있습니다. 덜 쓰는 아이콘을 구분선 왼쪽으로 옮겨 보세요.")
    }

    @MainActor
    func testFootprintsCenterPostsOnlyOnChange() {
        let center = IslandFootprints()
        var posts = 0
        let token = NotificationCenter.default.addObserver(forName: IslandFootprints.didChange, object: center, queue: nil) { _ in posts += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        center.replaceAll([1: airIsland])
        center.replaceAll([1: airIsland])
        XCTAssertEqual(posts, 1)
        center.replaceAll([:])
        XCTAssertEqual(posts, 2)
        XCTAssertTrue(center.byDisplay.isEmpty)
    }
}
