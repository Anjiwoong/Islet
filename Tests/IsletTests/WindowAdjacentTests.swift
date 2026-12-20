import XCTest
import CoreGraphics
@testable import Window
@testable import IsletCore

final class WindowAdjacentTests: XCTestCase {
    let full = [CGRect(x: 0, y: 0, width: 1470, height: 956),
                CGRect(x: 1470, y: -180, width: 1920, height: 1080)]
    let visible = [CGRect(x: 0, y: 32, width: 1470, height: 900),
                   CGRect(x: 1470, y: -155, width: 1920, height: 1055)]

    func testFirstPressLocalThenSecondPressNeighborHalf() {
        let first = WindowLayout.halfShortcutFrame(for: .rightHalf, window: CGRect(x: 100, y: 100, width: 800, height: 600),
                                                  visibleFrames: visible, fullFrames: full)!
        XCTAssertEqual(first, CGRect(x: 735, y: 32, width: 735, height: 900))
        let second = WindowLayout.halfShortcutFrame(for: .rightHalf, window: first, visibleFrames: visible, fullFrames: full)!
        XCTAssertEqual(second, CGRect(x: 2430, y: -155, width: 960, height: 1055))
        XCTAssertEqual(WindowLayout.halfShortcutFrame(for: .rightHalf, window: second, visibleFrames: visible, fullFrames: full), second)
    }

    func testLeftSymmetryAndWorkAreaRoundingTolerance() {
        var half = WindowLayout.frame(for: .leftHalf, window: .zero, screen: visible[1])
        half.origin.x += 1; half.size.width -= 1; half.origin.y += 1
        let target = WindowLayout.halfShortcutFrame(for: .leftHalf, window: half, visibleFrames: visible, fullFrames: full)
        XCTAssertEqual(target, WindowLayout.frame(for: .leftHalf, window: .zero, screen: visible[0]))
        var wide = half; wide.size.width += 30
        XCTAssertEqual(WindowLayout.halfShortcutFrame(for: .leftHalf, window: wide, visibleFrames: visible, fullFrames: full),
                       WindowLayout.frame(for: .leftHalf, window: .zero, screen: visible[1]))
    }

    func testPhysicalOrderAndNearestAlignedNeighbor() {
        let screens = [CGRect(x: 4000, y: 0, width: 1000, height: 800), full[1], full[0],
                       CGRect(x: 1470, y: -2000, width: 1000, height: 800)]
        XCTAssertEqual(WindowLayout.adjacentScreenIndex(from: 2, direction: .right, screens: screens), 1)
        XCTAssertEqual(WindowLayout.adjacentScreenIndex(from: 1, direction: .left, screens: screens), 2)
        XCTAssertNil(WindowLayout.adjacentScreenIndex(from: 2, direction: .left, screens: screens))
    }

    func testCurrentMacVerticalLayoutMovesToOtherScreenInEitherDirection() {
        let screens = [full[0], CGRect(x: -269, y: -1080, width: 1920, height: 1080)]
        for index in screens.indices {
            XCTAssertEqual(WindowLayout.adjacentScreenIndex(from: index, direction: .left, screens: screens), 1 - index)
            XCTAssertEqual(WindowLayout.adjacentScreenIndex(from: index, direction: .right, screens: screens), 1 - index)
        }
    }

    func testMeasuredVerticalHiDPIFramesRoundTripAfterExcludingPhysicalMirror() {
        // Actual AX coordinates: built-in, physical mirror destination, virtual 2× source.
        let frames = [CGRect(x: 0, y: 0, width: 1470, height: 956),
                      CGRect(x: -269, y: -1080, width: 1920, height: 1080),
                      CGRect(x: -269, y: -1080, width: 1920, height: 1080)]
        let indices = WindowLayout.independentScreenIndices(frames: frames, mirrored: [false, true, false])
        XCTAssertEqual(indices, [0, 2])
        let logical = indices.map { frames[$0] }
        let work = [CGRect(x: 0, y: 33, width: 1470, height: 870), frames[2]]
        for action in [WindowAction.leftHalf, .rightHalf] {
            let local = WindowLayout.frame(for: action, window: .zero, screen: work[0])
            let external = WindowLayout.halfShortcutFrame(for: action, window: local, visibleFrames: work, fullFrames: logical)!
            XCTAssertEqual(external, CGRect(x: action == .leftHalf ? -269 : 691, y: -1080, width: 960, height: 1080))
            XCTAssertEqual(WindowLayout.halfShortcutFrame(for: action, window: external, visibleFrames: work, fullFrames: logical), local)
        }
        XCTAssertEqual(WindowLayout.independentScreenIndices(frames: frames, mirrored: [false, false, false]), [0, 1])
    }

    func testVerticalFallbackRequiresExactlyTwoIndependentScreens() {
        let screens = [full[0], CGRect(x: 0, y: -1080, width: 1920, height: 1080),
                       CGRect(x: 0, y: -2160, width: 1920, height: 1080)]
        XCTAssertNil(WindowLayout.adjacentScreenIndex(from: 0, direction: .left, screens: screens))
        XCTAssertNil(WindowLayout.adjacentScreenIndex(from: 0, direction: .right, screens: screens))
        XCTAssertNil(WindowLayout.adjacentScreenIndex(from: 0, direction: .right, screens: [full[0], full[0]]))
    }

    func testDuplicateMirrorBoundsDoNotBecomeNeighbors() {
        let screens = [full[0], full[0], full[1]]
        XCTAssertEqual(WindowLayout.adjacentScreenIndex(from: 0, direction: .right, screens: screens), 2)
        XCTAssertNil(WindowLayout.adjacentScreenIndex(from: 0, direction: .left, screens: screens))
    }

    func testRepeatSuppressionUsesReleaseAndDoesNotAffectOtherShortcuts() {
        var gate = HotKeyPressGate()
        XCTAssertTrue(gate.shouldDeliver(1, pressed: true, allowsRepeat: false))
        for _ in 0..<20 { XCTAssertFalse(gate.shouldDeliver(1, pressed: true, allowsRepeat: false)) }
        XCTAssertTrue(gate.shouldDeliver(2, pressed: true, allowsRepeat: true))
        XCTAssertTrue(gate.shouldDeliver(2, pressed: true, allowsRepeat: true))
        XCTAssertFalse(gate.shouldDeliver(1, pressed: false, allowsRepeat: false))
        XCTAssertTrue(gate.shouldDeliver(1, pressed: true, allowsRepeat: false))
        gate.release(1)
        XCTAssertTrue(gate.shouldDeliver(1, pressed: true, allowsRepeat: false))
    }
}
