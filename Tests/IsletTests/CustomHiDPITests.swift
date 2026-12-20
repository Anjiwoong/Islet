import XCTest
@testable import Display

@MainActor
private final class HiDPIFake: HiDPIBackend {
    var availability: String?
    var starts = 0
    var restores = 0
    var connected = true
    var restoreResult = true
    var fail = false
    var delay = false
    func begin(_ request: HiDPIRequest, display: UInt32) async throws -> HiDPIResult {
        starts += 1
        if delay { try await Task.sleep(for: .seconds(10)) }
        if fail { throw HiDPIError.unavailable("시험 실패") }
        return HiDPIResult(summary: "검증된 모드", mode: DisplayMode(modeID: 2, width: request.width, height: request.height, pixelWidth: request.width * 2, pixelHeight: request.height * 2, refreshRate: 60))
    }
    func restore() -> Bool { restores += 1; return restoreResult }
    func isConnected() -> Bool { connected }
}

final class CustomHiDPITests: XCTestCase {
    func testValidationAndExactTwoTimesMatching() {
        XCTAssertFalse(HiDPIRequest(width: Int.max).isValid)
        XCTAssertFalse(HiDPIRequest(refreshRate: .nan).isValid)
        XCTAssertFalse(HiDPIRequest(refreshRate: 145).isValid)
        let request = HiDPIRequest()
        let standard = DisplayMode(modeID: 1, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 144)
        var hidpi = standard; hidpi.modeID = 2; hidpi.pixelWidth = 3840; hidpi.pixelHeight = 2160; hidpi.refreshRate = 60
        var high = hidpi; high.modeID = 3; high.refreshRate = 144
        XCTAssertFalse(request.matches(standard))
        XCTAssertEqual(request.directMode(in: [standard, hidpi, high]), high)
        XCTAssertEqual(HiDPIRequest(refreshRate: 120).directMode(in: [high, hidpi]), hidpi)
    }

    @MainActor private func display(builtin: Bool = false) -> DisplayInfo {
        DisplayInfo(id: 2, name: "시험 화면", isBuiltin: builtin, isMain: false, modes: [],
                    current: DisplayMode(modeID: 1, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 144))
    }
    @MainActor private func settle() async {
        // Let main-actor tasks and timer callbacks run without blocking the run loop.
        try? await Task.sleep(for: .milliseconds(50))
    }
    @MainActor func testBuiltinRejectedAndDoubleApplyRejected() async {
        let backend = HiDPIFake()
        let controller = CustomHiDPIController(backend: backend)
        controller.apply(HiDPIRequest(), to: display(builtin: true))
        await settle()
        XCTAssertEqual(backend.starts, 0)
        controller.apply(HiDPIRequest(), to: display())
        controller.apply(HiDPIRequest(), to: display())
        await settle()
        XCTAssertEqual(backend.starts, 1)
        XCTAssertNotNil(controller.pending)
        controller.restore()
    }
    @MainActor func testKeepDisconnectAndRestore() async {
        let backend = HiDPIFake()
        let controller = CustomHiDPIController(backend: backend)
        controller.apply(HiDPIRequest(), to: display())
        await settle()
        controller.keep()
        XCTAssertNil(controller.pending)
        XCTAssertEqual(controller.activeDisplay, 2)
        backend.connected = false
        controller.checkConnection()
        XCTAssertNil(controller.activeDisplay)
        XCTAssertEqual(backend.restores, 1)
    }
    @MainActor func testFailureRollsBackAndCanRetryRestoration() async {
        let backend = HiDPIFake(); backend.fail = true; backend.restoreResult = false
        let controller = CustomHiDPIController(backend: backend)
        controller.apply(HiDPIRequest(), to: display())
        await settle()
        XCTAssertNil(controller.pending)
        XCTAssertEqual(controller.activeDisplay, 2)
        XCTAssertTrue(controller.status?.contains("복원이 완료되지") == true)
        backend.restoreResult = true
        controller.restore()
        XCTAssertNil(controller.activeDisplay)
    }
    @MainActor func testCancelDuringCreationDoesNotPublishLateConfirmation() async {
        let backend = HiDPIFake(); backend.delay = true
        let controller = CustomHiDPIController(backend: backend)
        controller.apply(HiDPIRequest(), to: display())
        await settle()
        controller.restore()
        await settle()
        XCTAssertNil(controller.pending)
        XCTAssertNil(controller.activeDisplay)
        XCTAssertFalse(controller.isWorking)
        XCTAssertEqual(backend.restores, 1)
    }
    @MainActor func testConfirmationTimeoutRestores() async {
        let backend = HiDPIFake()
        let controller = CustomHiDPIController(backend: backend, confirmTimeout: 0.02)
        let restored = expectation(description: "확인 시간 초과 복원")
        controller.onPendingChange = { change in
            if change == nil { restored.fulfill() }
        }
        controller.apply(HiDPIRequest(), to: display())
        await fulfillment(of: [restored], timeout: 3)
        XCTAssertNil(controller.pending)
        XCTAssertNil(controller.activeDisplay)
        XCTAssertEqual(backend.restores, 1)
    }
}
