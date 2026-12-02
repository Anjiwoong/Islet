import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Window

final class WindowLayoutTests: XCTestCase {
    // 1440x900 화면, 메뉴바 25pt 를 뺀 visibleFrame (AX 좌표).
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)

    func testHalves() {
        XCTAssertEqual(WindowLayout.frame(for: .leftHalf, window: window, screen: screen),
                       CGRect(x: 0, y: 25, width: 720, height: 875))
        XCTAssertEqual(WindowLayout.frame(for: .rightHalf, window: window, screen: screen),
                       CGRect(x: 720, y: 25, width: 720, height: 875))
        XCTAssertEqual(WindowLayout.frame(for: .topHalf, window: window, screen: screen),
                       CGRect(x: 0, y: 25, width: 1440, height: 437))
        XCTAssertEqual(WindowLayout.frame(for: .bottomHalf, window: window, screen: screen),
                       CGRect(x: 0, y: 463, width: 1440, height: 437))
    }

    func testOddWidthRightHalfTouchesRightEdge() {
        let odd = CGRect(x: 0, y: 0, width: 1441, height: 900)
        let right = WindowLayout.frame(for: .rightHalf, window: window, screen: odd)
        XCTAssertEqual(right.maxX, odd.maxX)
    }

    func testMaximizeAndCenter() {
        XCTAssertEqual(WindowLayout.frame(for: .maximize, window: window, screen: screen), screen)
        XCTAssertEqual(WindowLayout.frame(for: .center, window: window, screen: screen),
                       CGRect(x: 320, y: 163, width: 800, height: 600))
        // 화면보다 큰 창은 화면 크기로 줄인다.
        let huge = CGRect(x: 0, y: 0, width: 3000, height: 2000)
        XCTAssertEqual(WindowLayout.frame(for: .center, window: huge, screen: screen), screen)
    }

    func testCocoaToAXConversion() {
        // 주 화면 높이 900, 그 위쪽(cocoa y=900)에 놓인 1920x1080 외장 화면.
        let external = CGRect(x: 0, y: 900, width: 1920, height: 1080)
        XCTAssertEqual(WindowLayout.axRect(fromCocoa: external, primaryScreenHeight: 900),
                       CGRect(x: 0, y: -1080, width: 1920, height: 1080))
        let primaryVisible = CGRect(x: 0, y: 0, width: 1440, height: 875) // cocoa: 아래 0, 위 메뉴바
        XCTAssertEqual(WindowLayout.axRect(fromCocoa: primaryVisible, primaryScreenHeight: 900), screen)
    }

    func testScreenSelectionAndCycling() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: 0, width: 1280, height: 800)
        let screens = [main, right, left] // NSScreen 순서는 위치 순이 아님
        XCTAssertEqual(WindowLayout.screenIndex(for: CGRect(x: 1300, y: 100, width: 400, height: 300), screens: screens), 1)
        XCTAssertEqual(WindowLayout.screenIndex(for: CGRect(x: 5000, y: 100, width: 100, height: 100), screens: screens), 1)
        // 왼→오 순환: left(2) → main(0) → right(1) → left(2)
        XCTAssertEqual(WindowLayout.nextScreenIndex(after: 2, screens: screens), 0)
        XCTAssertEqual(WindowLayout.nextScreenIndex(after: 0, screens: screens), 1)
        XCTAssertEqual(WindowLayout.nextScreenIndex(after: 1, screens: screens), 2)
    }

    func testMoveToScreenKeepsRelativeFrameAndStaysInside() {
        let source = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let target = CGRect(x: 1000, y: 0, width: 2000, height: 500)
        let moved = WindowLayout.moveToScreen(window: CGRect(x: 0, y: 500, width: 500, height: 500), from: source, to: target)
        XCTAssertEqual(moved, CGRect(x: 1000, y: 250, width: 1000, height: 250))
        // 반쯤 화면 밖에 있던 창도 대상 화면 안으로.
        let outside = WindowLayout.moveToScreen(window: CGRect(x: 800, y: 900, width: 400, height: 400), from: source, to: target)
        XCTAssertTrue(target.contains(outside), "\(outside)")
    }
}

@MainActor
final class WindowShortcutStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "IsletTests.Window.\(UUID().uuidString)"

    override func setUp() async throws { defaults = UserDefaults(suiteName: suite) }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testDefaultsAreCtrlOptionArrows() {
        let store = WindowShortcutStore(defaults: defaults)
        XCTAssertEqual(store.combo(for: .leftHalf)?.displayString, "⌃⌥←")
        XCTAssertEqual(store.combo(for: .maximize)?.displayString, "⌃⌥↩")
        XCTAssertEqual(store.combo(for: .center)?.displayString, "⌃⌥C")
        XCTAssertEqual(store.combo(for: .nextDisplay)?.displayString, "⌃⌥⌘→")
        // 기본값끼리 겹치지 않아야 한다.
        XCTAssertEqual(Set(WindowAction.allCases.map(\.defaultCombo)).count, WindowAction.allCases.count)
    }

    func testChangesPersistIncludingClearedAndDuplicateMoves() {
        let store = WindowShortcutStore(defaults: defaults)
        let custom = KeyCombo(keyCode: UInt32(kVK_ANSI_L), carbonModifiers: UInt32(cmdKey | optionKey))
        store.setCombo(custom, for: .leftHalf)
        store.setCombo(nil, for: .center)
        store.setCombo(WindowAction.maximize.defaultCombo, for: .topHalf) // maximize 에서 빼앗음

        let reloaded = WindowShortcutStore(defaults: defaults)
        XCTAssertEqual(reloaded.combo(for: .leftHalf), custom)
        XCTAssertNil(reloaded.combo(for: .center))
        XCTAssertNil(reloaded.combo(for: .maximize))
        XCTAssertEqual(reloaded.combo(for: .topHalf), WindowAction.maximize.defaultCombo)

        reloaded.resetToDefaults()
        XCTAssertEqual(WindowShortcutStore(defaults: defaults).combo(for: .center), WindowAction.center.defaultCombo)
    }
}
