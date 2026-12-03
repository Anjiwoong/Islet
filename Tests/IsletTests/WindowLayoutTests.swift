import XCTest
import AppKit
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
        // 875 은 홀수 → 경계(462.5)를 반올림해 위 438 / 아래 437, 틈 없이 맞닿는다.
        XCTAssertEqual(WindowLayout.frame(for: .topHalf, window: window, screen: screen),
                       CGRect(x: 0, y: 25, width: 1440, height: 438))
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
        XCTAssertNil(store.combo(for: .firstFourth)) // Magnet 에 기본값이 없는 정렬
        // 기본값끼리 겹치지 않아야 한다.
        let defaults = WindowAction.allCases.compactMap(\.defaultCombo)
        XCTAssertEqual(Set(defaults).count, defaults.count)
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

final class MagnetLayoutTests: XCTestCase {
    let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)

    func testMagnetDefaultShortcuts() {
        let expected: [WindowAction: String] = [
            .leftHalf: "⌃⌥←", .rightHalf: "⌃⌥→", .topHalf: "⌃⌥↑", .bottomHalf: "⌃⌥↓",
            .topLeftQuarter: "⌃⌥U", .topRightQuarter: "⌃⌥I", .bottomLeftQuarter: "⌃⌥J", .bottomRightQuarter: "⌃⌥K",
            .leftThird: "⌃⌥D", .centerThird: "⌃⌥F", .rightThird: "⌃⌥G",
            .leftTwoThirds: "⌃⌥E", .rightTwoThirds: "⌃⌥T",
            .maximize: "⌃⌥↩", .center: "⌃⌥C", .restore: "⌃⌥⌫",
            .nextDisplay: "⌃⌥⌘→", .previousDisplay: "⌃⌥⌘←",
        ]
        for action in WindowAction.allCases {
            XCTAssertEqual(action.defaultCombo?.displayString, expected[action], action.rawValue)
        }
    }

    func testEveryActionHasSectionAndTitle() {
        let covered = WindowAction.Section.allCases.flatMap(\.actions)
        XCTAssertEqual(covered.count, WindowAction.allCases.count)
        XCTAssertEqual(Set(WindowAction.allCases.map(\.title)).count, WindowAction.allCases.count)
    }

    func testQuartersAndThirdsTileWithoutGaps() {
        let f = { (a: WindowAction) in WindowLayout.frame(for: a, window: self.window, screen: self.screen) }
        XCTAssertEqual(f(.topLeftQuarter), CGRect(x: 0, y: 25, width: 720, height: 438))
        XCTAssertEqual(f(.bottomRightQuarter), CGRect(x: 720, y: 463, width: 720, height: 437))
        XCTAssertEqual(f(.leftThird), CGRect(x: 0, y: 25, width: 480, height: 875))
        XCTAssertEqual(f(.centerThird), CGRect(x: 480, y: 25, width: 480, height: 875))
        XCTAssertEqual(f(.rightThird).maxX, screen.maxX)
        XCTAssertEqual(f(.leftTwoThirds), CGRect(x: 0, y: 25, width: 960, height: 875))
        XCTAssertEqual(f(.rightTwoThirds), CGRect(x: 480, y: 25, width: 960, height: 875))
        XCTAssertEqual(f(.centerTwoThirds), CGRect(x: 240, y: 25, width: 960, height: 875))
        XCTAssertEqual(f(.middleThird).minY, f(.topThird).maxY)
        XCTAssertEqual(f(.bottomTwoThirds).maxY, screen.maxY)
    }

    func testFourthsAndSixths() {
        let f = { (a: WindowAction) in WindowLayout.frame(for: a, window: self.window, screen: self.screen) }
        XCTAssertEqual([f(.firstFourth), f(.secondFourth), f(.thirdFourth), f(.lastFourth)].map(\.minX), [0, 360, 720, 1080])
        XCTAssertEqual(f(.lastFourth).maxX, 1440)
        XCTAssertEqual(f(.leftThreeFourths).width, 1080)
        XCTAssertEqual(f(.rightThreeFourths), CGRect(x: 360, y: 25, width: 1080, height: 875))
        // 6분할: 3열 × 2행
        let sixths: [WindowAction] = [.topLeftSixth, .topCenterSixth, .topRightSixth, .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth]
        let area = sixths.map { f($0).width * f($0).height }.reduce(0, +)
        XCTAssertEqual(area, screen.width * screen.height)
        XCTAssertEqual(f(.bottomCenterSixth), CGRect(x: 480, y: 463, width: 480, height: 437))
    }

    func testPreviousDisplayCyclesBackward() {
        let screens = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 100, y: 0, width: 100, height: 100), CGRect(x: -100, y: 0, width: 100, height: 100)]
        XCTAssertEqual(WindowLayout.previousScreenIndex(before: 0, screens: screens), 2)
        XCTAssertEqual(WindowLayout.previousScreenIndex(before: 2, screens: screens), 1)
    }
}

final class RestoreMemoryTests: XCTestCase {
    let original = CGRect(x: 100, y: 100, width: 800, height: 600)
    let left = CGRect(x: 0, y: 25, width: 720, height: 875)
    let right = CGRect(x: 720, y: 25, width: 720, height: 875)

    func testRestoreReturnsFrameBeforeFirstArrangement() {
        var memory = RestoreMemory()
        memory.recordArrangement(window: 1, current: original, arranged: left)
        memory.recordArrangement(window: 1, current: left, arranged: right) // 연속 정렬
        XCTAssertEqual(memory.takeRestoreFrame(window: 1), original)
        XCTAssertNil(memory.takeRestoreFrame(window: 1)) // 한 번 쓰면 잊음
    }

    func testManualMoveAfterArrangementBecomesNewOriginal() {
        var memory = RestoreMemory()
        memory.recordArrangement(window: 1, current: original, arranged: left)
        let moved = CGRect(x: 300, y: 300, width: 500, height: 400)
        memory.recordArrangement(window: 1, current: moved, arranged: right)
        XCTAssertEqual(memory.takeRestoreFrame(window: 1), moved)
    }

    func testWindowsAreIndependentAndToleranceApplies() {
        var memory = RestoreMemory()
        memory.recordArrangement(window: 1, current: original, arranged: left)
        memory.recordArrangement(window: 2, current: right, arranged: left)
        // 앱이 최소 크기 때문에 1pt 다르게 놓았어도 연속 정렬로 본다.
        memory.recordArrangement(window: 1, current: left.offsetBy(dx: 1, dy: 0), arranged: right)
        XCTAssertEqual(memory.takeRestoreFrame(window: 1), original)
        XCTAssertEqual(memory.takeRestoreFrame(window: 2), right)
        XCTAssertNil(memory.takeRestoreFrame(window: 3))
    }
}

final class SnapZonesTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let zones = SnapZones()

    func testEdgesAndCorners() {
        XCTAssertEqual(zones.action(at: CGPoint(x: 0, y: 450), screen: screen), .leftHalf)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1439, y: 450), screen: screen), .rightHalf)
        XCTAssertEqual(zones.action(at: CGPoint(x: 720, y: 0), screen: screen), .maximize)
        XCTAssertEqual(zones.action(at: CGPoint(x: 0, y: 0), screen: screen), .topLeftQuarter)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1439, y: 10), screen: screen), .topRightQuarter)
        XCTAssertEqual(zones.action(at: CGPoint(x: 20, y: 899), screen: screen), .bottomLeftQuarter)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1439, y: 899), screen: screen), .bottomRightQuarter)
        XCTAssertNil(zones.action(at: CGPoint(x: 720, y: 450), screen: screen))
        XCTAssertNil(zones.action(at: CGPoint(x: 2000, y: 450), screen: screen))
    }

    func testBottomEdgeThirdsAndSlideToTwoThirds() {
        XCTAssertEqual(zones.action(at: CGPoint(x: 300, y: 899), screen: screen), .leftThird)
        XCTAssertEqual(zones.action(at: CGPoint(x: 720, y: 899), screen: screen), .centerThird)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1100, y: 899), screen: screen), .rightThird)
        XCTAssertEqual(zones.action(at: CGPoint(x: 720, y: 899), screen: screen, bottomSlideStart: 0), .leftTwoThirds)
        XCTAssertEqual(zones.action(at: CGPoint(x: 300, y: 899), screen: screen, bottomSlideStart: 1), .leftTwoThirds)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1100, y: 899), screen: screen, bottomSlideStart: 1), .rightTwoThirds)
        // 왼쪽 → 오른쪽 끝까지 건너뛰면 두 칸이 이웃하지 않으므로 그냥 1/3.
        XCTAssertEqual(zones.action(at: CGPoint(x: 1100, y: 899), screen: screen, bottomSlideStart: 0), .rightThird)
    }

    func testPortraitScreen() {
        let portrait = CGRect(x: 1440, y: -500, width: 1080, height: 1920)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1440, y: -500 + 300), screen: portrait), .topThird)
        XCTAssertEqual(zones.action(at: CGPoint(x: 2519, y: -500 + 960), screen: portrait), .middleThird)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1440, y: -500 + 1700), screen: portrait), .bottomThird)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1900, y: 1419), screen: portrait), .bottomHalf)
        XCTAssertEqual(zones.action(at: CGPoint(x: 1900, y: -500), screen: portrait), .maximize)
    }
}

final class MenuKeyEquivalentTests: XCTestCase {
    func testArrowAndLetterEquivalents() {
        let left = WindowAction.leftHalf.defaultCombo!.menuKeyEquivalent!
        XCTAssertEqual(left.key, String(Character(UnicodeScalar(NSLeftArrowFunctionKey)!)))
        XCTAssertEqual(left.modifiers, [.control, .option])
        XCTAssertEqual(WindowAction.topLeftQuarter.defaultCombo!.menuKeyEquivalent!.key, "u")
        XCTAssertEqual(WindowAction.restore.defaultCombo!.menuKeyEquivalent!.key, "\u{8}")
        XCTAssertEqual(WindowAction.nextDisplay.defaultCombo!.menuKeyEquivalent!.modifiers, [.control, .option, .command])
    }
}

final class DragProbeTests: XCTestCase {
    func testChecksAreRateLimited() {
        var probe = DragProbe()
        XCTAssertEqual(probe.next(at: 10.00), .check)
        XCTAssertEqual(probe.next(at: 10.01), .skip)   // 0.05초 안 → 묻지 않음
        XCTAssertEqual(probe.next(at: 10.04), .skip)
        XCTAssertEqual(probe.next(at: 10.06), .check)
    }

    func testGivesUpAfterWindow() {
        var probe = DragProbe()
        XCTAssertEqual(probe.next(at: 5.0), .check)
        XCTAssertEqual(probe.next(at: 5.29), .check)
        XCTAssertEqual(probe.next(at: 5.31), .giveUp)
        XCTAssertEqual(probe.next(at: 5.40), .giveUp)
    }

    func testGivesUpAfterMaxChecks() {
        var probe = DragProbe()
        probe.window = 10
        for i in 0..<5 { XCTAssertEqual(probe.next(at: Double(i) * 0.1), .check) }
        XCTAssertEqual(probe.next(at: 0.6), .giveUp)
    }

    func testStartsAtFirstDragEvent() {
        // 버튼을 누르고 한참 있다가 끌기 시작해도 첫 드래그부터 센다.
        var probe = DragProbe()
        XCTAssertEqual(probe.next(at: 100), .check)
        XCTAssertEqual(probe.next(at: 100.1), .check)
    }
}
