import XCTest
@testable import Island
import IsletCore

final class IslandNoticeCardTests: XCTestCase {
    private let notchScreen = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                             notch: CGSize(width: 185, height: 32), menuBarHeight: 32, placement: .overMenuBar)

    func testAppNotificationUsesCardOtherEventsKeepWings() {
        let message = IsletEvent(kind: .appNotification, symbol: "app", title: "김민지", detail: "응 좋아!", appBundleIdentifier: "com.apple.MobileSMS")
        guard case .card(let height) = IslandNotice.mode(for: message, geometry: notchScreen) else { return XCTFail("알림은 카드") }
        XCTAssertGreaterThan(height, notchScreen.collapsedHeight + 40, "노치 아래로 넓게 펼쳐진다")
        let volume = IsletEvent(kind: .volume, symbol: "speaker", title: "볼륨", progress: 0.5)
        guard case .notification = IslandNotice.mode(for: volume, geometry: notchScreen) else { return XCTFail("볼륨은 날개") }
        XCTAssertTrue(IslandGeometry.Mode.card(height: 100).isNotification)
        XCTAssertTrue(IslandGeometry.Mode.card(height: 100).isCard)
        XCTAssertFalse(IslandGeometry.Mode.notification(left: 40, right: 40).isCard)
    }

    func testCardWidthFollowsScreenWithLimits() {
        // 1512pt 노치 화면: 화면의 30%(454) 보다 노치 양옆 140pt 씩(185 + 280) 이 더 넓다.
        XCTAssertEqual(notchScreen.noticeCardWidth, 465)
        // 넓은 외장 모니터: 최대 폭에서 멈춘다.
        let wide = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 3008, height: 1692), notch: nil, menuBarHeight: 24, placement: .belowMenuBar)
        XCTAssertEqual(wide.noticeCardWidth, IslandGeometry.noticeCardWidthRange.upperBound)
        // 좁은 화면: 최소 폭, 그래도 화면 안에.
        let small = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1024, height: 768), notch: nil, menuBarHeight: 24, placement: .belowMenuBar)
        XCTAssertEqual(small.noticeCardWidth, IslandGeometry.noticeCardWidthRange.lowerBound)
        let tiny = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 360, height: 640), notch: nil, menuBarHeight: 24, placement: .belowMenuBar)
        XCTAssertEqual(tiny.noticeCardWidth, 360 - IslandGeometry.noticeCardScreenMargin * 2)
        // 카드는 화면 가운데, 위쪽은 화면 맨 위(노치)에 붙는다.
        let f = notchScreen.frame(for: .card(height: 120))
        XCTAssertEqual(f.midX, 756, accuracy: 0.6)
        XCTAssertEqual(f.maxY, 982)
        XCTAssertEqual(f.height, 120)
    }

    func testBodyLineCountAndEllipsisLimit() {
        let none = IslandNoticeLayout(geometry: notchScreen, title: "김민지", body: nil, hasThumbnail: false)
        XCTAssertEqual(none.bodyLines, 0)
        let short = IslandNoticeLayout(geometry: notchScreen, title: "김민지", body: "응 좋아!", hasThumbnail: false)
        XCTAssertEqual(short.bodyLines, 1)
        let long = IslandNoticeLayout(geometry: notchScreen, title: "박서준", body: String(repeating: "시안을 검토해 주세요. ", count: 40), hasThumbnail: false)
        XCTAssertEqual(long.bodyLines, IslandNoticeLayout.maxBodyLines, "넘치면 3줄에서 말줄임")
        XCTAssertGreaterThan(long.height, short.height)
        // 빈칸만 있는 본문은 없는 것으로.
        XCTAssertEqual(IslandNoticeLayout(geometry: notchScreen, title: "a", body: "  \n", hasThumbnail: false).bodyLines, 0)
    }

    func testThumbnailNarrowsTextColumn() {
        let plain = IslandNoticeLayout(geometry: notchScreen, title: "이도윤", body: "사진", hasThumbnail: false)
        let photo = IslandNoticeLayout(geometry: notchScreen, title: "이도윤", body: "사진", hasThumbnail: true)
        XCTAssertNil(plain.thumbnailSize)
        XCTAssertEqual(photo.thumbnailSize, photo.iconSize)
        XCTAssertEqual(plain.textWidth - photo.textWidth, photo.iconSize + IslandNoticeLayout.spacing)
        XCTAssertEqual(plain.width, photo.width)
    }

    func testLargerTextGrowsCard() {
        let body = "오늘 저녁 7시에 강남역에서 보는 거 맞지? 늦으면 연락 줘!"
        let normal = IslandNoticeLayout(geometry: notchScreen, title: "김민지", body: body, hasThumbnail: false, scale: 1)
        let large = IslandNoticeLayout(geometry: notchScreen, title: "김민지", body: body, hasThumbnail: false,
                                       scale: IslandNoticeLayout.textScale(for: .accessibility2))
        XCTAssertGreaterThan(large.height, normal.height)
        XCTAssertGreaterThan(large.iconSize, normal.iconSize)
        XCTAssertGreaterThanOrEqual(large.bodyLines, normal.bodyLines)
        XCTAssertEqual(IslandNoticeLayout.textScale(for: .large), 1)
        XCTAssertLessThan(IslandNoticeLayout.textScale(for: .small), 1)
    }

    func testFloatingCardWithoutNotchHasOwnHeader() {
        let below = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080), notch: nil, menuBarHeight: 24, placement: .belowMenuBar)
        let layout = IslandNoticeLayout(geometry: below, title: "김민지", body: "응", hasThumbnail: false)
        XCTAssertEqual(layout.headerHeight, IslandNoticeLayout.floatingHeaderHeight)
        XCTAssertFalse(below.attachedToTop)
        XCTAssertEqual(below.frame(for: .card(height: layout.height)).maxY, 1080 - 24 - 6, "메뉴바 아래에 떠 있다")
    }

    func testStackPeekLayersAreCapped() {
        XCTAssertEqual(IslandNoticeLayout.peekLayers(stacked: 0), 0)
        XCTAssertEqual(IslandNoticeLayout.peekLayers(stacked: 1), 1)
        XCTAssertEqual(IslandNoticeLayout.peekLayers(stacked: 7), IslandNoticeLayout.maxPeekLayers)
    }

    func testHoverPausesWithoutExpandingAndResumesWithMinimum() {
        // 카드 위에 올려도 펼치지 않는다 (사라지는 타이머만 멈춤).
        XCTAssertEqual(IslandHover.action(for: .init(inside: true, isExpanded: false, isPinned: false, isCard: true)), .none)
        XCTAssertEqual(IslandHover.action(for: .init(inside: true, isExpanded: false, isPinned: false)), .expand)
        // 올려 둔 동안은 위치를 계속 본다 (내리는 순간 다시 타이머를 건다).
        XCTAssertTrue(IslandHover.needsTracking([.init(inside: true, isExpanded: false, isPinned: false, isCard: true)], pendingWork: false))
        XCTAssertEqual(IslandNoticeTimer.resumeDelay(remaining: 0.2), IslandNoticeTimer.minimumAfterHover)
        XCTAssertEqual(IslandNoticeTimer.resumeDelay(remaining: 4), 4)
    }
}
