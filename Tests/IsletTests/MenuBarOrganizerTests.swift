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

    func testSeparatorItselfIsNotCountedAsIcon() {
        // 숨기는 동안 구분선은 노치 오른쪽까지 길게 늘어나 있다 (1000 보다 짧을 수 있음).
        let separator = CGRect(x: 830, y: 0, width: 300, height: 24)
        XCTAssertTrue(MenuBarOrganizerRules.isSeparator(CGRect(x: 830.5, y: 0, width: 300, height: 24), separator: separator))
        XCTAssertFalse(MenuBarOrganizerRules.isSeparator(CGRect(x: 1134, y: 0, width: 24, height: 24), separator: separator))
    }
}
