import XCTest
import CoreGraphics
@testable import KeyboardClean

final class KeyboardCleanCountdownTests: XCTestCase {
    func testRemainingSecondsAndFinish() {
        let start = Date(timeIntervalSince1970: 1000)
        let c = KeyboardCleanCountdown(startDate: start, duration: 60)
        XCTAssertEqual(c.remainingSeconds(at: start), 60)
        XCTAssertEqual(c.remainingSeconds(at: start.addingTimeInterval(0.4)), 60)
        XCTAssertEqual(c.remainingSeconds(at: start.addingTimeInterval(59.5)), 1)
        XCTAssertEqual(c.remainingSeconds(at: start.addingTimeInterval(60)), 0)
        XCTAssertEqual(c.remainingSeconds(at: start.addingTimeInterval(90)), 0)
        XCTAssertFalse(c.isFinished(at: start.addingTimeInterval(59.9)))
        XCTAssertTrue(c.isFinished(at: start.addingTimeInterval(60)))
    }

    func testFormat() {
        XCTAssertEqual(KeyboardCleanCountdown.format(60), "1:00")
        XCTAssertEqual(KeyboardCleanCountdown.format(5), "0:05")
        XCTAssertEqual(KeyboardCleanCountdown.format(605), "10:05")
    }
}

final class KeyboardBlockerMaskTests: XCTestCase {
    func testBlocksAllKeyboardEventTypesButNotMouse() {
        for type in [CGEventType.keyDown, .keyUp, .flagsChanged] {
            XCTAssertTrue(KeyboardBlocker.shouldBlock(type), "\(type.rawValue)")
        }
        // 미디어·밝기 키 (NX_SYSDEFINED = 14)
        XCTAssertTrue(KeyboardBlocker.shouldBlock(CGEventType(rawValue: 14)!))
        for type in [CGEventType.leftMouseDown, .leftMouseUp, .mouseMoved, .leftMouseDragged,
                     .rightMouseDown, .scrollWheel, .otherMouseDown] {
            XCTAssertFalse(KeyboardBlocker.shouldBlock(type), "\(type.rawValue)")
        }
    }

    @MainActor
    func testStartWithoutPermissionFailsWithReason() {
        let blocker = KeyboardBlocker()
        XCTAssertThrowsError(try blocker.start(accessibilityGranted: false)) { error in
            XCTAssertEqual(error as? KeyboardBlocker.StartError, .permissionDenied)
        }
        XCTAssertFalse(blocker.isActive)
        XCTAssertFalse(KeyboardBlocker.StartError.tapCreationFailed.message.isEmpty)
    }
}

@MainActor
final class KeyboardCleanSettingsTests: XCTestCase {
    func testDefaultClampAndPersist() {
        let suite = "IsletTests.KeyboardClean.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = KeyboardCleanSettings(defaults: defaults)
        XCTAssertEqual(settings.durationSeconds, 60)
        settings.durationSeconds = 120
        XCTAssertEqual(KeyboardCleanSettings(defaults: defaults).durationSeconds, 120)
        settings.durationSeconds = 5000
        XCTAssertEqual(settings.durationSeconds, 600)
        settings.durationSeconds = 1
        XCTAssertEqual(settings.durationSeconds, 10)
        XCTAssertEqual(KeyboardCleanSettings(defaults: defaults).durationSeconds, 10)
    }
}
