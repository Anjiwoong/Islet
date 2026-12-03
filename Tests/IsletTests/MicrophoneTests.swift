import XCTest
@testable import Microphone
@testable import IsletCore

final class MicrophoneTests: XCTestCase {
    func testMuteMethodPrefersMuteProperty() {
        XCTAssertEqual(MicMute.method(muteSettable: true, volumeSettable: true), .muteProperty)
        XCTAssertEqual(MicMute.method(muteSettable: true, volumeSettable: false), .muteProperty)
        XCTAssertEqual(MicMute.method(muteSettable: false, volumeSettable: true), .volumeZero)
        XCTAssertEqual(MicMute.method(muteSettable: false, volumeSettable: false), .unsupported)
    }

    func testIsMuted() {
        XCTAssertTrue(MicMute.isMuted(muteValue: true, volume: 0.8))
        XCTAssertTrue(MicMute.isMuted(muteValue: false, volume: 0))
        XCTAssertFalse(MicMute.isMuted(muteValue: false, volume: 0.3))
        XCTAssertFalse(MicMute.isMuted(muteValue: false, volume: nil))
    }

    func testRestoreVolume() {
        XCTAssertEqual(MicMute.restoreVolume(saved: 0.4), 0.4)
        XCTAssertEqual(MicMute.restoreVolume(saved: nil), 0.75)
        XCTAssertEqual(MicMute.restoreVolume(saved: 0.01), 0.75)   // 거의 0 이면 들리는 값으로
        XCTAssertEqual(MicMute.restoreVolume(saved: 1.5), 1)
    }

    func testUsageTrackerIgnoresAppsAlreadyUsingAtStart() {
        var tracker = UsageTracker()
        let t0 = Date()
        XCTAssertEqual(tracker.update([10, 20], now: t0), [])
        XCTAssertEqual(tracker.update([10, 20, 30], now: t0.addingTimeInterval(1)), [30])
        XCTAssertEqual(tracker.update([10, 20, 30], now: t0.addingTimeInterval(2)), [])
    }

    func testUsageTrackerCooldownForQuickRestart() {
        var tracker = UsageTracker()
        let t0 = Date()
        _ = tracker.update([], now: t0)
        XCTAssertEqual(tracker.update([5], now: t0), [5])
        XCTAssertEqual(tracker.update([], now: t0.addingTimeInterval(5)), [])
        XCTAssertEqual(tracker.update([5], now: t0.addingTimeInterval(10)), [])       // 30초 안에 다시: 알리지 않음
        XCTAssertEqual(tracker.update([], now: t0.addingTimeInterval(20)), [])
        XCTAssertEqual(tracker.update([5], now: t0.addingTimeInterval(60)), [5])     // 오래 지나면 다시 알림
        XCTAssertEqual(tracker.update([5, 7, 6], now: t0.addingTimeInterval(61)), [6, 7])
    }

    func testCandidateBundleIDs() {
        XCTAssertEqual(MicUsage.candidateBundleIDs("com.example.Browser.helper.Renderer"),
                       ["com.example.Browser.helper.Renderer", "com.example.Browser.helper", "com.example.Browser", "com.example"])
        XCTAssertEqual(MicUsage.candidateBundleIDs("com.example"), ["com.example"])
    }

    func testCameraStarted() {
        XCTAssertTrue(MicUsage.cameraStarted(previous: false, current: true))
        XCTAssertFalse(MicUsage.cameraStarted(previous: true, current: true))
        XCTAssertFalse(MicUsage.cameraStarted(previous: true, current: false))
    }

    @MainActor
    func testSettingsDefaultsAndLegacyDecode() throws {
        let settings = MicrophoneSettings(defaults: UserDefaults(suiteName: "islet.test.mic.\(UUID().uuidString)")!)
        XCTAssertTrue(settings.values.enabled)
        XCTAssertFalse(settings.values.usageAlerts)
        XCTAssertTrue(settings.values.showInMenuBar)
        XCTAssertEqual(settings.values.hotKey?.displayString, "⌃⌥⌘M")
        // 예전 저장값(일부 키만)도 나머지는 기본값으로.
        let decoded = try JSONDecoder().decode(MicrophoneSettings.Values.self, from: Data(#"{"usageAlerts":true}"#.utf8))
        XCTAssertTrue(decoded.usageAlerts)
        XCTAssertEqual(decoded.hotKey, MicrophoneSettings.defaultHotKey)
        let cleared = try JSONDecoder().decode(MicrophoneSettings.Values.self, from: Data(#"{"hotKey":null}"#.utf8))
        XCTAssertNil(cleared.hotKey)
    }

    @MainActor
    func testTileOffByDefaultAndDetail() {
        let store = QuickLayoutStore(defaults: UserDefaults(suiteName: "islet.test.mic.layout.\(UUID().uuidString)")!)
        XCTAssertFalse(store.values.notchTiles.isEnabled(.microphone))
        XCTAssertFalse(store.values.panelTiles.isEnabled(.microphone))
        XCTAssertTrue(QuickTile.notchCandidates.contains(.microphone))
        XCTAssertTrue(QuickTile.panelCandidates.contains(.microphone))
        let tools = QuickTools()
        tools.micShortcut = "⌃⌥⌘M"
        XCTAssertEqual(tools.micDetail, "켜짐 · ⌃⌥⌘M")
        tools.micMuted = true
        tools.micShortcut = ""
        XCTAssertEqual(tools.micDetail, "꺼짐")
    }

    func testShortcutDoesNotConflictWithKnownShortcuts() {
        XCTAssertNil(ShortcutConflicts.warning(for: MicrophoneSettings.defaultHotKey, isletOwners: [], systemShortcuts: []))
    }
}
