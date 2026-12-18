import XCTest
@testable import IsletCore
@testable import Island

/// 외부 모니터 크기 맞춤: 화면별 배율과 배율을 적용한 크기 계산.
final class IslandScaleTests: XCTestCase {
    private func scale(_ w: CGFloat, _ h: CGFloat, menuBar: CGFloat = 24, notch: Bool = false, builtin: Bool = false,
                       _ pref: IslandExternalSize = .auto) -> CGFloat {
        IslandGeometry.contentScale(screenSize: CGSize(width: w, height: h), menuBarHeight: menuBar, hasNotch: notch,
                                    isBuiltin: builtin, preference: pref)
    }

    private func external(_ w: CGFloat, _ h: CGFloat, menuBar: CGFloat = 24, placement: IslandPlacement = .overMenuBar,
                          _ pref: IslandExternalSize = .auto) -> IslandGeometry {
        IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: w, height: h), notch: nil, menuBarHeight: menuBar, placement: placement,
                       scale: scale(w, h, menuBar: menuBar, pref))
    }

    func testNotchAndBuiltinScreensKeepScaleOne() {
        for pref in IslandExternalSize.allCases {
            XCTAssertEqual(scale(1512, 982, menuBar: 38, notch: true, pref), 1)
            XCTAssertEqual(scale(1440, 900, builtin: true, pref), 1)
        }
    }

    func testNotchScreenSizesUnchanged() {
        let notchScreen = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                                         menuBarHeight: 37, placement: .overMenuBar,
                                         scale: scale(1512, 982, menuBar: 37, notch: true))
        let plain = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                                   menuBarHeight: 37, placement: .overMenuBar)
        XCTAssertEqual(notchScreen, plain)
        XCTAssertEqual(notchScreen.layout, notchScreen)
        XCTAssertEqual(notchScreen.size(for: .expanded), CGSize(width: 580, height: 150))
        XCTAssertEqual(notchScreen.size(for: .collapsed(hasActivity: false)), CGSize(width: 185, height: 32))
        XCTAssertEqual(notchScreen.noticeCardWidth, 465)
    }

    func testAutoScaleFollowsMenuBarAndScreenSize() {
        let fhd = scale(1920, 1080)
        let qhd = scale(2560, 1440)
        let small = scale(1280, 720)
        XCTAssertEqual(fhd, 0.79, accuracy: 0.011)
        XCTAssertEqual(qhd, 0.86, accuracy: 0.011)
        XCTAssertEqual(small, IslandGeometry.scaleRange.lowerBound, "작은 화면도 최소값 아래로는 줄이지 않는다")
        XCTAssertLessThan(fhd, qhd)
        XCTAssertLessThan(qhd, 1)
        // 큰 화면도 1(내장 노치 화면 크기)을 넘지 않는다.
        XCTAssertEqual(scale(6016, 3384), 1)
        // 메뉴바가 두꺼우면 덜 줄어든다. 메뉴바 높이를 모르면(0) 24 로 본다.
        XCTAssertGreaterThan(scale(1920, 1080, menuBar: 30), fhd)
        XCTAssertEqual(scale(1920, 1080, menuBar: 0), fhd)
    }

    func testFixedPreferences() {
        XCTAssertEqual(scale(1920, 1080, .small), 0.75)
        XCTAssertEqual(scale(1920, 1080, .medium), 0.85)
        XCTAssertEqual(scale(1920, 1080, .large), 1)
    }

    func testScaledSizesAreProportional() {
        let g = external(1920, 1080)
        let s = g.scale
        let base = g.layout
        XCTAssertEqual(base.scale, 1)
        // 접힌 가상 노치는 메뉴바 높이 그대로 (그리기 기준 높이를 배율만큼 줄이면 메뉴바 높이).
        XCTAssertEqual(g.collapsedHeight, 24)
        XCTAssertEqual(g.size(for: .collapsed(hasActivity: false)).height, 24)
        XCTAssertEqual(g.size(for: .collapsed(hasActivity: false)).width, (IslandGeometry.virtualNotchWidth * s).rounded())
        // 펼친 아일랜드·알림 날개·카드 모두 같은 비율로 작아진다.
        for mode: IslandGeometry.Mode in [.expanded, .notification(left: 120, right: 200), .card(height: 120)] {
            let layout = base.size(for: mode), actual = g.size(for: mode)
            XCTAssertEqual(actual.width, (layout.width * s).rounded(), "\(mode)")
            XCTAssertEqual(actual.height, (layout.height * s).rounded(), "\(mode)")
            XCTAssertLessThan(actual.width, layout.width)
        }
        XCTAssertLessThan(g.size(for: .expanded).width, 580)
        XCTAssertLessThan(g.noticeCardWidth, IslandGeometry(screenFrame: g.screenFrame, notch: nil, menuBarHeight: 24,
                                                            placement: .overMenuBar).noticeCardWidth)
        // 화면 위에 붙고, 가운데 기준 치우침도 같은 비율.
        let frame = g.frame(for: .notification(left: 120, right: 200))
        XCTAssertEqual(frame.maxY, 1080)
        XCTAssertEqual(g.horizontalOffset(for: .notification(left: 120, right: 200)), 40 * s, accuracy: 0.001)
        // 둘레 버튼 영역도 줄어든다.
        let expanded = g.frame(for: .expanded)
        XCTAssertEqual(g.interactiveFrame(for: .expanded, placement: .bottom).height - expanded.height, IslandGeometry.ringBand * s, accuracy: 0.001)
    }

    func testSmallerScreenIsSmallerThanLarger() {
        let small = external(1280, 720), large = external(2560, 1440)
        XCTAssertLessThan(small.size(for: .expanded).width, large.size(for: .expanded).width)
        XCTAssertLessThan(small.size(for: .notification(left: 100, right: 100)).width,
                          large.size(for: .notification(left: 100, right: 100)).width)
        // 최소 배율이라도 펼친 화면은 원래의 70% 이상.
        XCTAssertGreaterThanOrEqual(small.size(for: .expanded).width, (580 * IslandGeometry.scaleRange.lowerBound).rounded())
    }

    func testBelowMenuBarPlacementScales() {
        let g = external(1920, 1080, placement: .belowMenuBar)
        XCTAssertEqual(g.collapsedHeight, (28 * g.scale).rounded())
        XCTAssertEqual(g.topY, 1080 - 24 - IslandGeometry.gap * g.scale, accuracy: 0.001)
    }

    @MainActor
    func testExternalSizeSettingPersistsAndDefaultsToAuto() {
        let defaults = makeTestDefaults()
        let settings = IslandSettings(defaults: defaults)
        XCTAssertEqual(settings.values.externalSize, .auto)
        settings.values.externalSize = .small
        XCTAssertEqual(IslandSettings(defaults: defaults).values.externalSize, .small)
    }
}
