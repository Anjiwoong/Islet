import XCTest
import CoreGraphics
import IsletCore
@testable import Island

/// 펼친 아일랜드 닫힘 규칙: 커서가 안에 있으면 유지, 나가면 유예 뒤 닫힘.
final class IslandDismissRuleTests: XCTestCase {
    typealias H = IslandHover.State
    typealias P = IslandHover.Pending

    let panel = CGRect(x: 400, y: 800, width: 580, height: 150)

    // MARK: 안에 있는 동안은 접히지 않는다

    func testExpandedStaysWhileCursorInside() {
        for expandOnHover in [true, false] {
            for mouseDown in [true, false] {
                let state = H(inside: true, isExpanded: true, wasInside: true, isMouseDown: mouseDown)
                XCTAssertEqual(IslandHover.action(for: state, expandOnHover: expandOnHover), .none)
            }
        }
    }

    func testClickInsideExpandedDoesNothing() {
        // 아일랜드 안(버튼 사이 빈 곳·여백 포함)을 누르면 아무것도 하지 않는다.
        XCTAssertEqual(IslandTap.action(mode: .expanded, event: nil), .none)
        // 접힌 노치를 누르면 펼친다.
        XCTAssertEqual(IslandTap.action(mode: .collapsed(hasActivity: true), event: nil), .expand)
        // 날개: 다른 앱 알림은 그 앱 열기, 스크린샷은 그 화면 펼치기.
        let app = IsletEvent(kind: .general, symbol: "bell", title: "알림", appBundleIdentifier: "com.example.app")
        XCTAssertEqual(IslandTap.action(mode: .notification(left: 60, right: 80), event: app), .openApp("com.example.app"))
        let shot = IsletEvent(kind: .screenshot, symbol: "camera", title: "스크린샷")
        XCTAssertEqual(IslandTap.action(mode: .notification(left: 60, right: 80), event: shot), .openTab(.screenshots))
    }

    func testClickInsidePanelOrNearEdgeDoesNotClose() {
        // 패널 안쪽 아무 곳.
        XCTAssertFalse(IslandHitRegion.closesOnClick(at: CGPoint(x: panel.midX, y: panel.midY), frame: panel, isExpanded: true))
        XCTAssertFalse(IslandHitRegion.closesOnClick(at: CGPoint(x: panel.minX + 1, y: panel.minY + 1), frame: panel, isExpanded: true))
        // 가장자리를 몇 pt 벗어난 클릭도 안으로 본다.
        let nearEdge = CGPoint(x: panel.maxX + IslandHitRegion.expandedMargin - 1, y: panel.minY - IslandHitRegion.expandedMargin + 1)
        XCTAssertFalse(IslandHitRegion.closesOnClick(at: nearEdge, frame: panel, isExpanded: true))
        // 여유 밖 클릭은 닫는다.
        let outside = CGPoint(x: panel.midX, y: panel.minY - IslandHitRegion.expandedMargin - 2)
        XCTAssertTrue(IslandHitRegion.closesOnClick(at: outside, frame: panel, isExpanded: true))
        // 접혀 있으면 바깥 클릭으로 할 일이 없다.
        XCTAssertFalse(IslandHitRegion.closesOnClick(at: outside, frame: panel, isExpanded: false))
    }

    func testExpandedHoverMarginIsWiderThanCollapsed() {
        XCTAssertGreaterThan(IslandHitRegion.expandedMargin, IslandHitRegion.collapsedMargin)
        let justOutside = CGPoint(x: panel.midX, y: panel.minY - 6)
        XCTAssertTrue(IslandHitRegion.contains(justOutside, frame: panel, isExpanded: true))
        XCTAssertFalse(IslandHitRegion.contains(justOutside, frame: panel, isExpanded: false))
    }

    // MARK: 나가면 유예 뒤 닫힘, 유예 중 돌아오면 유지

    func testLeavingCollapsesAfterGrace() {
        XCTAssertGreaterThanOrEqual(IslandHover.collapseGrace, 0.3)
        XCTAssertLessThanOrEqual(IslandHover.collapseGrace, 0.5)
        let out = H(inside: false, isExpanded: true, wasInside: true)
        XCTAssertEqual(IslandHover.action(for: out), .collapse)
        XCTAssertEqual(IslandHover.action(for: out, expandOnHover: false), .collapse, "클릭으로 펼친 경우도 같은 규칙")

        // t=10 에 나감 → 10.4 에 접힘. 그 사이 다시 판단해도 처음 정한 시각을 지킨다.
        let first = P.next(nil, action: .collapse, now: 10)
        XCTAssertEqual(first, P(action: .collapse, deadline: 10 + IslandHover.collapseGrace))
        let again = P.next(first, action: .collapse, now: 10.2)
        XCTAssertEqual(again, first)
        XCTAssertFalse(again!.isDue(now: 10.2))
        XCTAssertTrue(again!.isDue(now: 10 + IslandHover.collapseGrace))
    }

    func testReturningDuringGraceCancels() {
        let pending = P.next(nil, action: .collapse, now: 10)
        // 유예 중에 다시 들어오면 할 일이 없어 예약이 지워진다.
        let back = IslandHover.action(for: H(inside: true, isExpanded: true, wasInside: true))
        XCTAssertNil(P.next(pending, action: back, now: 10.2))
        // 다시 나가면 유예를 처음부터 센다.
        let leftAgain = P.next(nil, action: .collapse, now: 10.3)
        XCTAssertEqual(leftAgain?.deadline, 10.3 + IslandHover.collapseGrace)
    }

    func testHoldingMouseButtonOutsideDoesNotCollapse() {
        // 버튼을 누르거나 진행 막대를 끄는 중에 가장자리를 벗어나도 접지 않는다.
        XCTAssertEqual(IslandHover.action(for: H(inside: false, isExpanded: true, wasInside: true, isMouseDown: true)), .none)
    }

    func testOpenedWithCursorOutsideWaitsUntilCursorEnters() {
        // 메뉴바 패널에서 보관함을 연 경우: 커서가 한 번도 들어오지 않았으면 저절로 접지 않는다.
        XCTAssertEqual(IslandHover.action(for: H(inside: false, isExpanded: true, wasInside: false)), .none)
        var was = IslandHover.wasInside(previous: false, inside: false, isExpanded: true)
        XCTAssertFalse(was)
        was = IslandHover.wasInside(previous: was, inside: true, isExpanded: true)
        XCTAssertTrue(was)
        was = IslandHover.wasInside(previous: was, inside: false, isExpanded: true)
        XCTAssertTrue(was, "들어왔다 나가면 그때부터 닫힘 규칙을 따른다")
        XCTAssertFalse(IslandHover.wasInside(previous: was, inside: false, isExpanded: false), "접히면 지운다")
    }

    func testExpandStillWaitsShortly() {
        XCTAssertEqual(P.next(nil, action: .expand, now: 5)?.deadline, 5 + IslandHover.expandDelay)
        // 펼침 예약 중에 동작이 바뀌면 새로 정한다.
        let expand = P.next(nil, action: .expand, now: 5)
        XCTAssertEqual(P.next(expand, action: .collapse, now: 5.1), P(action: .collapse, deadline: 5.1 + IslandHover.collapseGrace))
    }

    // MARK: 안에 있는 동안 저절로 접히는 타이머 멈춤

    func testAutoDismissTimerPausesWhileCursorInside() {
        // 곡 변경 같은 날개 표시도, 알림 카드도 올려 둔 동안 멈춘다.
        XCTAssertTrue(IslandHover.pausesNotice(H(inside: true, isExpanded: false, isNotification: true)))
        XCTAssertTrue(IslandHover.pausesNotice(H(inside: true, isExpanded: false, isNotification: true, isCard: true)))
        XCTAssertFalse(IslandHover.pausesNotice(H(inside: false, isExpanded: false, isNotification: true)))
        XCTAssertFalse(IslandHover.pausesNotice(H(inside: true, isExpanded: false)))
        // 올림 펼치기를 꺼도 날개 위에 올려 둔 동안 위치를 본다 (내리는 순간 타이머를 다시 건다).
        XCTAssertTrue(IslandHover.needsTracking([H(inside: true, isExpanded: false, isNotification: true)], pendingWork: false,
                                                expandOnHover: false))
        XCTAssertEqual(IslandNoticeTimer.resumeDelay(remaining: 0.1), IslandNoticeTimer.minimumAfterHover)
    }

    // MARK: 재생 컨트롤 크기

    func testMediaControlHitAreas() {
        XCTAssertGreaterThanOrEqual(IslandMediaControls.buttonHitWidth, 36)
        XCTAssertGreaterThanOrEqual(IslandMediaControls.playHitWidth, 36)
        XCTAssertGreaterThanOrEqual(IslandMediaControls.buttonHitHeight, 36)
        XCTAssertGreaterThanOrEqual(IslandMediaControls.minimumHitSize, 36)
        // 겉모습 배치는 예전과 같다: 아이콘 사이 50pt, 자리 폭 132pt (32pt 버튼 셋 + 18pt 간격 둘).
        XCTAssertEqual(IslandMediaControls.iconSpacing, 32 + 18)
        XCTAssertEqual(IslandMediaControls.groupLayoutWidth, 32 * 3 + 18 * 2)
        // 넘치는 폭은 양옆 여백(왼쪽 14pt 간격 · 오른쪽 패널 안쪽 16pt)보다 작다.
        XCTAssertGreaterThanOrEqual(IslandMediaControls.groupOverflow, 0)
        XCTAssertLessThan(IslandMediaControls.groupOverflow, 14)
        // 진행 막대는 가늘게 그리되 넉넉하게 잡힌다.
        XCTAssertGreaterThanOrEqual(IslandMediaControls.seekHitHeight, IslandMediaControls.seekBarHeight * 5)
        XCTAssertGreaterThanOrEqual(IslandMediaControls.seekHitHeight, IslandMediaControls.seekLayoutHeight)
    }
}
