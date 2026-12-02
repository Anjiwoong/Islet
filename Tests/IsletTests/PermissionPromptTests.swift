import XCTest
@testable import IsletCore

@MainActor
final class PermissionPromptTests: XCTestCase {
    func testPromptsOnlyOnceAndRechecksLive() {
        var granted = false
        var requests: [Permission] = []
        let throttle = PermissionPromptThrottle(isGranted: { _ in granted }, request: { requests.append($0) })

        XCTAssertFalse(throttle.ensure(.accessibility))
        XCTAssertFalse(throttle.ensure(.accessibility))
        XCTAssertFalse(throttle.ensure(.accessibility))
        XCTAssertEqual(requests, [.accessibility]) // 단축키를 여러 번 눌러도 안내는 한 번

        XCTAssertFalse(throttle.ensure(.screenRecording))
        XCTAssertEqual(requests, [.accessibility, .screenRecording]) // 권한 종류별로 따로

        granted = true // 시스템 설정에서 허용 → 재시작 없이 바로 동작
        XCTAssertTrue(throttle.ensure(.accessibility))
        XCTAssertEqual(requests.count, 2)
    }
}
