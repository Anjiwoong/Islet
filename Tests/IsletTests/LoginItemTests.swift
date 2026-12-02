import XCTest
import ServiceManagement
@testable import IsletCore

final class FakeLoginItemService: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    var registerCalls = 0
    var unregisterCalls = 0
    var needsApproval = false
    var failRegister = false

    func register() throws {
        registerCalls += 1
        if failRegister { throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "실패"]) }
        status = needsApproval ? .requiresApproval : .enabled
    }
    func unregister() throws {
        unregisterCalls += 1
        status = .notRegistered
    }
}

@MainActor
final class LoginItemTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "IsletTests.LoginItem.\(UUID().uuidString)"

    override func setUp() async throws { defaults = UserDefaults(suiteName: suite) }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testDefaultRegistersOnceOnFirstLaunch() {
        let service = FakeLoginItemService()
        let c = LoginItemController(service: service, defaults: defaults)
        c.applyDefaultIfNeeded(eligible: true)
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertTrue(c.isEnabled)

        // 다음 실행: 다시 등록하지 않음
        LoginItemController(service: service, defaults: defaults).applyDefaultIfNeeded(eligible: true)
        XCTAssertEqual(service.registerCalls, 1)
    }

    func testUserTurningOffStaysOff() {
        let service = FakeLoginItemService()
        let c = LoginItemController(service: service, defaults: defaults)
        c.applyDefaultIfNeeded(eligible: true)
        c.setEnabled(false)
        XCTAssertFalse(c.isEnabled)
        // 재시작해도 자동으로 다시 켜지지 않음
        let next = LoginItemController(service: service, defaults: defaults)
        next.applyDefaultIfNeeded(eligible: true)
        XCTAssertFalse(next.isEnabled)
        XCTAssertEqual(service.registerCalls, 1)
    }

    func testNotEligibleBuildDoesNotRegisterOrConsumeDefault() {
        let service = FakeLoginItemService()
        LoginItemController(service: service, defaults: defaults).applyDefaultIfNeeded(eligible: false)
        XCTAssertEqual(service.registerCalls, 0)
        // 나중에 /Applications 에서 실행하면 그때 기본값 적용
        LoginItemController(service: service, defaults: defaults).applyDefaultIfNeeded(eligible: true)
        XCTAssertEqual(service.registerCalls, 1)
    }

    func testRequiresApprovalAndErrors() {
        let service = FakeLoginItemService()
        service.needsApproval = true
        let c = LoginItemController(service: service, defaults: defaults)
        c.setEnabled(true)
        XCTAssertTrue(c.requiresApproval)
        XCTAssertTrue(c.isEnabled)

        service.failRegister = true
        service.status = .notRegistered
        c.setEnabled(true)
        XCTAssertEqual(c.lastError, "실패")
        XCTAssertFalse(c.isEnabled)
    }
}
