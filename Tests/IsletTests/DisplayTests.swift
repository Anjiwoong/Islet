import XCTest
import CoreGraphics
import SwiftUI
import IsletCore
@testable import Display

/// 실제 디스플레이를 건드리지 않는 가짜 백엔드.
@MainActor
private final class FakeBackend: DisplayBackend {
    var displays: [(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool)]
    var modes: [CGDirectDisplayID: [DisplayMode]]
    var current: [CGDirectDisplayID: DisplayMode]
    var setCalls: [(DisplayMode, CGDirectDisplayID)] = []
    var persistences: [DisplayModePersistence] = []
    /// 시스템 설정에 저장된 모드 (`.permanent` 로 바꿀 때만 바뀜).
    var saved: [CGDirectDisplayID: DisplayMode] = [:]
    var failSet = false

    init(displays: [(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool)],
         modes: [CGDirectDisplayID: [DisplayMode]], current: [CGDirectDisplayID: DisplayMode]) {
        self.displays = displays
        self.modes = modes
        self.current = current
    }

    func activeDisplays() -> [(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool)] { displays }
    func modes(for display: CGDirectDisplayID) -> [DisplayMode] { modes[display] ?? [] }
    func currentMode(for display: CGDirectDisplayID) -> DisplayMode? { current[display] }
    func setMode(_ mode: DisplayMode, for display: CGDirectDisplayID, persistence: DisplayModePersistence) -> Bool {
        setCalls.append((mode, display))
        persistences.append(persistence)
        guard !failSet else { return false }
        current[display] = mode
        if persistence == .permanent { saved[display] = mode }
        return true
    }
    func observeChanges(_ handler: (() -> Void)?) {}
}

private func mode(_ id: Int32, _ w: Int, _ h: Int, scale: Int = 1, hz: Double = 60,
                  flags: UInt32 = 0, usable: Bool = true) -> DisplayMode {
    DisplayMode(modeID: id, width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale,
                refreshRate: hz, ioFlags: flags, isUsableForDesktopGUI: usable)
}

private let defaultFlag: UInt32 = 0x4
private let nativeFlag: UInt32 = 0x0200_0000

final class DisplayModeTests: XCTestCase {
    func testHiDPIAndLabels() {
        let m = mode(1, 1512, 982, scale: 2, hz: 120)
        XCTAssertTrue(m.isHiDPI)
        XCTAssertEqual(m.resolutionText, "1512 × 982")
        XCTAssertEqual(m.summary, "1512 × 982 · HiDPI · 120Hz")
        XCTAssertEqual(mode(2, 1920, 1080, hz: 59.94).refreshText, "59.94Hz")
        XCTAssertEqual(mode(3, 1920, 1080, hz: 50.5).refreshText, "50.5Hz")
        XCTAssertNil(mode(4, 1440, 900, hz: 0).refreshText)
        XCTAssertEqual(mode(4, 1440, 900, hz: 0).summary, "1440 × 900")
        XCTAssertFalse(mode(5, 2560, 1440).isHiDPI)
    }

    func testMergeDropsDuplicatesAndUnusableModes() {
        let modes = [
            mode(10, 1920, 1080, hz: 60),
            mode(11, 1920, 1080, hz: 60, flags: defaultFlag),     // 같은 모양: 기본 표시가 있는 쪽을 대표로
            mode(12, 1920, 1080, hz: 59.94),                       // 주사율이 다르면 따로
            mode(13, 1920, 1080, scale: 2, hz: 60),               // HiDPI 는 따로
            mode(14, 640, 480, usable: false),                     // 데스크톱에 못 쓰는 모드는 뺀다
        ]
        let merged = DisplayModeCatalog.merged(modes)
        XCTAssertEqual(merged.map(\.modeID), [13, 11, 12])
    }

    func testMergeKeepsCurrentAsRepresentativeAndKeepsFlags() {
        let current = mode(10, 1920, 1080)
        let merged = DisplayModeCatalog.merged([current, mode(11, 1920, 1080, flags: defaultFlag)], current: current)
        XCTAssertEqual(merged.map(\.modeID), [10])
        XCTAssertTrue(merged[0].isDefault, "합친 모드가 기본 표시를 잃지 않아야 한다")
    }

    func testMergeKeepsCurrentEvenIfUnusable() {
        let current = mode(20, 800, 600, usable: false)
        let merged = DisplayModeCatalog.merged([current, mode(21, 1920, 1080)], current: current)
        XCTAssertEqual(Set(merged.map(\.modeID)), [20, 21])
    }

    func testSortOrderWidestFirstHiDPIFirstHigherRefreshFirst() {
        let modes = [mode(1, 1280, 800, scale: 2), mode(2, 1728, 1117, scale: 2, hz: 60), mode(3, 1728, 1117, scale: 2, hz: 120),
                     mode(4, 1728, 1117, hz: 120), mode(5, 3456, 2234, hz: 120)]
        XCTAssertEqual(DisplayModeCatalog.sorted(modes).map(\.modeID), [5, 3, 2, 4, 1])
    }

    func testDefaultModePrefersDefaultFlagThenNative() {
        let withDefault = [mode(1, 3024, 1964, hz: 120, flags: nativeFlag), mode(2, 1512, 982, scale: 2, hz: 120, flags: defaultFlag),
                           mode(3, 1512, 982, scale: 2, hz: 60, flags: defaultFlag)]
        XCTAssertEqual(DisplayModeCatalog.defaultMode(in: withDefault)?.modeID, 2)
        let nativeOnly = [mode(1, 2560, 1440, flags: nativeFlag), mode(2, 1920, 1080)]
        XCTAssertEqual(DisplayModeCatalog.defaultMode(in: nativeOnly)?.modeID, 1)
        XCTAssertNil(DisplayModeCatalog.defaultMode(in: [mode(1, 1920, 1080)]))
    }

    func testVisibleFiltersByKindAndRefreshButKeepsCurrent() {
        let current = mode(4, 1920, 1080, hz: 60)
        let modes = DisplayModeCatalog.merged([mode(1, 1920, 1080, scale: 2, hz: 120), mode(2, 1920, 1080, scale: 2, hz: 60),
                                               mode(3, 2560, 1440, hz: 120), current], current: current)
        XCTAssertEqual(DisplayModeCatalog.refreshRates(in: modes), [12000, 6000])
        XCTAssertEqual(DisplayModeCatalog.visible(modes, filter: .hiDPI, refresh: 12000, current: current).map(\.modeID), [1, 4])
        XCTAssertEqual(DisplayModeCatalog.visible(modes, filter: .standard, refresh: nil, current: current).map(\.modeID), [3, 4])
        XCTAssertEqual(DisplayModeCatalog.visible(modes, filter: .all, refresh: 6000, current: current).map(\.modeID), [2, 4])
        XCTAssertTrue(DisplayModeCatalog.hasBothKinds(modes))
        XCTAssertFalse(DisplayModeCatalog.hasBothKinds([mode(1, 1920, 1080)]))
    }

    func testFindMatchesByIDThenByShape() {
        let list = [mode(1, 1920, 1080), mode(2, 1280, 720)]
        XCTAssertEqual(DisplayModeCatalog.find(mode(2, 1, 1), in: list)?.modeID, 2)
        XCTAssertEqual(DisplayModeCatalog.find(mode(99, 1280, 720), in: list)?.modeID, 2)
        XCTAssertNil(DisplayModeCatalog.find(mode(99, 800, 600), in: list))
    }
}

@MainActor
final class DisplayControllerTests: XCTestCase {
    private let builtinID: CGDirectDisplayID = 1
    private let externalID: CGDirectDisplayID = 2
    private let original = mode(10, 1512, 982, scale: 2, hz: 120, flags: defaultFlag)
    private let larger = mode(11, 1728, 1117, scale: 2, hz: 120)

    private func makeBackend() -> FakeBackend {
        FakeBackend(displays: [(externalID, "외장 모니터", false, false), (builtinID, "내장 화면", true, true)],
                    modes: [builtinID: [original, larger, mode(12, 1512, 982, scale: 2, hz: 120)],
                            externalID: [mode(20, 2560, 1440, flags: nativeFlag), mode(21, 1920, 1080)]],
                    current: [builtinID: original, externalID: mode(20, 2560, 1440, flags: nativeFlag)])
    }

    func testReloadOrdersBuiltinFirstAndMergesModes() {
        let controller = DisplayController(backend: makeBackend())
        controller.reload()
        XCTAssertEqual(controller.displays.map(\.id), [builtinID, externalID])
        XCTAssertEqual(controller.displays[0].modes.map(\.modeID), [11, 10])
        XCTAssertEqual(controller.displays[0].defaultMode?.modeID, 10)
        XCTAssertEqual(controller.summary, "1512 × 982 · HiDPI")
    }

    func testApplyThenKeep() {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend, confirmTimeout: 60)
        var shown: [PendingModeChange?] = []
        controller.onPendingChange = { shown.append($0) }
        controller.reload()

        XCTAssertTrue(controller.apply(larger, to: builtinID))
        XCTAssertEqual(controller.pending?.previous.modeID, 10)
        XCTAssertEqual(controller.pending?.applied.modeID, 11)
        XCTAssertEqual(controller.display(builtinID)?.current?.modeID, 11)

        XCTAssertNil(backend.saved[builtinID], "확인 전에는 저장하지 않는다 (강제 종료돼도 저장된 모드는 그대로)")
        XCTAssertEqual(backend.persistences, [.session])

        controller.keep()
        XCTAssertNil(controller.pending)
        XCTAssertEqual(backend.current[builtinID]?.modeID, 11)
        XCTAssertEqual(backend.saved[builtinID]?.modeID, 11, "'유지' 를 누르면 저장한다")
        XCTAssertEqual(backend.persistences, [.session, .permanent])
        XCTAssertEqual(shown.count, 2)
        XCTAssertNil(shown.last ?? nil)
    }

    func testApplyThenRevertRestoresPreviousMode() {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend, confirmTimeout: 60)
        controller.reload()
        controller.apply(larger, to: builtinID)
        controller.revert()
        XCTAssertNil(controller.pending)
        XCTAssertEqual(backend.current[builtinID]?.modeID, 10)
        XCTAssertEqual(backend.setCalls.map(\.0.modeID), [11, 10])
        XCTAssertEqual(backend.persistences, [.session, .session])
        XCTAssertTrue(backend.saved.isEmpty, "되돌릴 때도 저장된 모드는 건드리지 않는다")
    }

    func testFailedKeepReportsError() {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend, confirmTimeout: 60)
        controller.reload()
        controller.apply(larger, to: builtinID)
        backend.failSet = true
        controller.keep()
        XCTAssertNil(controller.pending)
        XCTAssertNotNil(controller.lastError)
    }

    func testTimeoutRevertsAutomatically() async throws {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend, confirmTimeout: 0.2)
        controller.reload()
        controller.apply(larger, to: builtinID)
        XCTAssertNotNil(controller.pending)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNil(controller.pending)
        XCTAssertEqual(backend.current[builtinID]?.modeID, 10)
        XCTAssertTrue(backend.saved.isEmpty)
    }

    func testPendingDeadlineAndRemaining() {
        let fixed = Date(timeIntervalSince1970: 1_000)
        let controller = DisplayController(backend: makeBackend(), confirmTimeout: 15, now: { fixed })
        controller.reload()
        controller.apply(larger, to: builtinID)
        XCTAssertEqual(controller.pending?.deadline, fixed.addingTimeInterval(15))
        XCTAssertEqual(controller.pending?.remaining(at: fixed.addingTimeInterval(10)), 5)
        XCTAssertEqual(controller.pending?.remaining(at: fixed.addingTimeInterval(30)), 0)
        controller.keep()
    }

    func testApplyingSameModeDoesNothing() {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend)
        controller.reload()
        XCTAssertTrue(controller.apply(original, to: builtinID))
        XCTAssertNil(controller.pending)
        XCTAssertTrue(backend.setCalls.isEmpty)
    }

    func testFailedApplyLeavesNoPending() {
        let backend = makeBackend()
        backend.failSet = true
        let controller = DisplayController(backend: backend)
        controller.reload()
        XCTAssertFalse(controller.apply(larger, to: builtinID))
        XCTAssertNil(controller.pending)
        XCTAssertNotNil(controller.lastError)
    }

    func testNewApplyKeepsEarlierPendingChange() {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend, confirmTimeout: 60)
        controller.reload()
        controller.apply(larger, to: builtinID)
        controller.apply(mode(21, 1920, 1080), to: externalID)
        XCTAssertEqual(controller.pending?.displayID, externalID)
        XCTAssertEqual(backend.current[builtinID]?.modeID, 11, "앞선 변경은 유지로 정해진다")
        XCTAssertEqual(backend.saved[builtinID]?.modeID, 11)
        controller.revert()
        XCTAssertEqual(backend.current[externalID]?.modeID, 20)
    }

    func testDisconnectingPendingDisplayEndsWaiting() {
        let backend = makeBackend()
        let controller = DisplayController(backend: backend, confirmTimeout: 60)
        controller.reload()
        controller.apply(mode(21, 1920, 1080), to: externalID)
        backend.displays.removeAll { $0.id == externalID }
        controller.reload()
        XCTAssertNil(controller.pending)
        XCTAssertEqual(controller.displays.map(\.id), [builtinID])
    }

    func testDisplayTileIsPanelAndNotchCandidate() {
        XCTAssertTrue(QuickTile.panelCandidates.contains(.display))
        XCTAssertTrue(QuickTile.notchCandidates.contains(.display))
    }
}

@MainActor
final class DisplaySettingsLayoutTests: XCTestCase {
    /// 종류·주사율 고르기가 있어도 설정 페이지가 창 폭보다 넓어지지 않는다 (예전엔 최소 폭이 744pt 로 커져 사이드바가 밀렸다).
    func testSettingsPageFitsNarrowWidth() {
        let id: CGDirectDisplayID = 7
        let current = mode(1, 1512, 982, scale: 2, hz: 120, flags: defaultFlag)
        let backend = FakeBackend(displays: [(id, "내장 디스플레이", true, true)],
                                  modes: [id: [current, mode(2, 1512, 982, scale: 2, hz: 60), mode(3, 3024, 1964, hz: 120, flags: nativeFlag),
                                               mode(4, 1728, 1117, scale: 2, hz: 120)]],
                                  current: [id: current])
        let controller = DisplayController(backend: backend)
        controller.reload()
        XCTAssertTrue(DisplayModeCatalog.hasBothKinds(controller.displays[0].modes))
        XCTAssertGreaterThan(DisplayModeCatalog.refreshRates(in: controller.displays[0].modes).count, 1)
        let host = NSHostingController(rootView: DisplaySettingsView(controller: controller))
        for width in [480.0, 640.0] {
            XCTAssertLessThanOrEqual(host.sizeThatFits(in: CGSize(width: width, height: 3000)).width, width)
        }
    }
}
