import CoreGraphics
import SwiftUI

/// 스냅샷용 예시 디스플레이: 내장 화면과, 4K 에서는 30Hz 까지만 되고 60Hz 는 낮은 해상도에만 있는 외장 모니터.
/// 모드를 바꾸지 않는다 (setMode 는 늘 실패).
@MainActor
final class DemoDisplayBackend: DisplayBackend {
    static let builtinID: CGDirectDisplayID = 1
    static let externalID: CGDirectDisplayID = 2

    private static func mode(_ id: Int32, _ w: Int, _ h: Int, scale: Int = 1, hz: Double, flags: UInt32 = 0) -> DisplayMode {
        DisplayMode(modeID: id, width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, refreshRate: hz, ioFlags: flags)
    }

    static let builtinModes = [mode(1, 1470, 956, scale: 2, hz: 60, flags: DisplayMode.defaultFlag),
                               mode(2, 1710, 1112, scale: 2, hz: 60), mode(3, 1280, 832, scale: 2, hz: 60)]
    static let externalModes = [
        mode(10, 3840, 2160, hz: 30, flags: DisplayMode.nativeFlag), mode(11, 3840, 2160, hz: 25), mode(12, 3840, 2160, hz: 24),
        mode(20, 2560, 1440, hz: 60), mode(21, 2560, 1440, hz: 30),
        mode(30, 1920, 1080, scale: 2, hz: 30, flags: DisplayMode.defaultFlag),
        mode(31, 1920, 1080, hz: 60), mode(32, 1920, 1080, hz: 30),
        mode(40, 1600, 900, hz: 60), mode(50, 1280, 720, scale: 2, hz: 60), mode(51, 1280, 720, hz: 60),
    ]

    func activeDisplays() -> [(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool)] {
        [(Self.builtinID, "내장 디스플레이", true, true), (Self.externalID, "외장 모니터", false, false)]
    }
    func modes(for display: CGDirectDisplayID) -> [DisplayMode] {
        display == Self.builtinID ? Self.builtinModes : Self.externalModes
    }
    func currentMode(for display: CGDirectDisplayID) -> DisplayMode? { modes(for: display).first }
    func setMode(_ mode: DisplayMode, for display: CGDirectDisplayID, persistence: DisplayModePersistence) -> Bool { false }
    func observeChanges(_ handler: (() -> Void)?) {}
    func transport(for display: CGDirectDisplayID) -> DisplayTransport? {
        display == Self.externalID ? DisplayTransport(upstream: "DP", downstream: "HDMI") : nil
    }
}

extension DisplayFeature {
    /// 스냅샷용 설정 페이지: 예시 외장 모니터(4K 30Hz)에서 60Hz 를 고른 상태.
    public static func snapshotSettingsView() -> AnyView {
        let controller = DisplayController(backend: DemoDisplayBackend())
        controller.reload()
        return AnyView(DisplaySettingsView(controller: controller, wantedRates: [DemoDisplayBackend.externalID: 6000]))
    }

    /// 스냅샷용 메뉴바 패널 디스플레이 영역.
    public static func snapshotQuickView() -> AnyView {
        let controller = DisplayController(backend: DemoDisplayBackend())
        controller.reload()
        return AnyView(DisplayQuickView(controller: controller))
    }
}
