import XCTest
@testable import KeepAwake

@MainActor
final class KeepAwakeTests: XCTestCase {
    func testActivateIndefinitelyHoldsAssertionUntilDeactivated() {
        let controller = KeepAwakeController()
        XCTAssertTrue(controller.activate(for: nil))
        XCTAssertTrue(controller.isActive)
        XCTAssertNil(controller.endDate)
        XCTAssertNotEqual(controller.currentAssertionID, 0)
        XCTAssertEqual(controller.statusText, "켜짐 (무기한)")

        controller.deactivate()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.currentAssertionID, 0)
        XCTAssertEqual(controller.statusText, "꺼짐")
    }

    func testTimedActivationSetsEndDateAndExpires() async throws {
        let fixed = Date(timeIntervalSince1970: 1_000_000)
        let controller = KeepAwakeController(now: { fixed })
        var changes = 0
        controller.onChange = { changes += 1 }

        controller.activate(for: 0.2)
        XCTAssertEqual(controller.endDate, fixed.addingTimeInterval(0.2))
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(controller.currentAssertionID, 0)
        XCTAssertEqual(changes, 2)
    }

    func testReactivatingKeepsSingleAssertion() {
        let controller = KeepAwakeController()
        controller.activate(for: 3600)
        let first = controller.currentAssertionID
        controller.activate(for: nil)
        XCTAssertEqual(controller.currentAssertionID, first)
        XCTAssertNil(controller.endDate)
        controller.deactivate()
    }
}
