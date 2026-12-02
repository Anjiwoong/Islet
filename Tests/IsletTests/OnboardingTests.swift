import XCTest
@testable import IsletCore

@MainActor
final class OnboardingTests: XCTestCase {
    func testStepsOrder() {
        let flow = OnboardingFlow(featureCount: 3)
        XCTAssertEqual(flow.steps, [
            .welcome, .feature(0), .feature(1), .feature(2), .recordingChoice,
            .permission(.accessibility), .permission(.inputMonitoring), .permission(.screenRecording), .permission(.bluetooth),
            .done,
        ])
        XCTAssertTrue(flow.isFirst)
        XCTAssertEqual(flow.progress, 0)
    }

    func testNavigationClampsAndSkips() {
        var flow = OnboardingFlow(featureCount: 1)
        flow.back()
        XCTAssertEqual(flow.step, .welcome)
        flow.next(); flow.next()
        XCTAssertEqual(flow.step, .recordingChoice)
        flow.next()
        XCTAssertEqual(flow.step, .permission(.accessibility))
        XCTAssertEqual(flow.permissionPosition(of: .accessibility)?.index, 1)
        XCTAssertEqual(flow.permissionPosition(of: .bluetooth)?.index, 4)
        XCTAssertEqual(flow.permissionPosition(of: .bluetooth)?.count, 4)
        flow.skipToEnd()
        XCTAssertEqual(flow.step, .done)
        XCTAssertTrue(flow.isLast)
        flow.next()
        XCTAssertEqual(flow.step, .done)
        XCTAssertEqual(flow.progress, 1)
    }

    func testShowsOnlyUntilCompleted() {
        let defaults = UserDefaults(suiteName: "OnboardingTests-\(UUID().uuidString)")!
        let state = OnboardingState(defaults: defaults)
        XCTAssertTrue(state.shouldShowOnLaunch)
        state.markCompleted()
        XCTAssertFalse(OnboardingState(defaults: defaults).shouldShowOnLaunch)
    }

    func testEveryOnboardingPermissionHasTitleAndSettingsAnchor() {
        for p in OnboardingFlow.permissions {
            XCTAssertFalse(p.title.isEmpty)
            XCTAssertFalse(p.symbol.isEmpty)
        }
        XCTAssertEqual(Set(OnboardingFlow.permissions), Set(Permission.allCases))
    }
}
