import AppKit
import XCTest
@testable import IsletCore
@testable import Island

final class MediaKeyTests: XCTestCase {
    /// data1: 키 종류 << 16 | 상태(0x0A 누름, 0x0B 뗌) << 8
    private func data(_ key: Int, down: Bool) -> Int { (key << 16) | ((down ? 0x0A : 0x0B) << 8) }

    func testDecodePress() {
        XCTAssertEqual(MediaKeys.press(subtype: 8, data1: data(0, down: true), flags: [])?.key, .volumeUp)
        XCTAssertEqual(MediaKeys.press(subtype: 8, data1: data(1, down: false), flags: [])?.isDown, false)
        XCTAssertEqual(MediaKeys.press(subtype: 8, data1: data(7, down: true), flags: [])?.key, .mute)
        XCTAssertEqual(MediaKeys.press(subtype: 8, data1: data(3, down: true), flags: [])?.key, .brightnessDown)
        XCTAssertEqual(MediaKeys.press(subtype: 8, data1: data(0, down: true), flags: [.shift, .option])?.fine, true)
        XCTAssertEqual(MediaKeys.press(subtype: 8, data1: data(0, down: true), flags: [.option])?.optionOnly, true)
        // 재생·키보드 조명 키, 다른 subtype 은 상관없음
        XCTAssertNil(MediaKeys.press(subtype: 8, data1: data(16, down: true), flags: []))
        XCTAssertNil(MediaKeys.press(subtype: 8, data1: data(21, down: true), flags: []))
        XCTAssertNil(MediaKeys.press(subtype: 7, data1: data(0, down: true), flags: []))
    }

    private var all: MediaKeys.Capabilities {
        MediaKeys.Capabilities(islandCanShowVolume: true, islandCanShowBrightness: true, volumeSettable: true, muteSettable: true,
                               brightnessSettable: true)
    }

    func testDecideHandlesOnlyWhatIsletCanShowAndChange() {
        let up = MediaKeys.Press(key: .volumeUp, isDown: true, fine: false, optionOnly: false)
        XCTAssertEqual(MediaKeys.decide(up, capabilities: all, cursorOnBuiltIn: false), .handle(up))
        // 뗄 때는 삼키기만
        var release = up; release.isDown = false
        XCTAssertEqual(MediaKeys.decide(release, capabilities: all, cursorOnBuiltIn: false), .swallow)
        // 볼륨 조절이 없는 장치 → 시스템
        var c = all; c.volumeSettable = false
        XCTAssertEqual(MediaKeys.decide(up, capabilities: c, cursorOnBuiltIn: false), .pass)
        // 아일랜드가 못 띄우면(전체 화면·펼침·표시 끔) → 시스템
        c = all; c.islandCanShowVolume = false
        XCTAssertEqual(MediaKeys.decide(up, capabilities: c, cursorOnBuiltIn: false), .pass)
        // 음소거를 못 바꾸는 장치의 음소거 키 → 시스템
        let mute = MediaKeys.Press(key: .mute, isDown: true, fine: false, optionOnly: false)
        c = all; c.muteSettable = false
        XCTAssertEqual(MediaKeys.decide(mute, capabilities: c, cursorOnBuiltIn: false), .pass)
        // ⌥ 만: 시스템 설정 열기 그대로
        XCTAssertEqual(MediaKeys.decide(MediaKeys.Press(key: .volumeUp, isDown: true, fine: false, optionOnly: true),
                                        capabilities: all, cursorOnBuiltIn: false), .pass)
    }

    func testBrightnessOnlyOnBuiltInDisplay() {
        let up = MediaKeys.Press(key: .brightnessUp, isDown: true, fine: false, optionOnly: false)
        XCTAssertEqual(MediaKeys.decide(up, capabilities: all, cursorOnBuiltIn: true), .handle(up))
        XCTAssertEqual(MediaKeys.decide(up, capabilities: all, cursorOnBuiltIn: false), .pass) // 외장 모니터 위
        var c = all; c.brightnessSettable = false
        XCTAssertEqual(MediaKeys.decide(up, capabilities: c, cursorOnBuiltIn: true), .pass)
    }

    func testStepSnapsToGridAndClamps() {
        XCTAssertEqual(MediaKeys.step(0.5, up: true, fine: false), 0.5625)
        XCTAssertEqual(MediaKeys.step(0.5, up: false, fine: false), 0.4375)
        XCTAssertEqual(MediaKeys.step(0.5, up: true, fine: true), 0.515625)
        XCTAssertEqual(MediaKeys.step(1, up: true, fine: false), 1)
        XCTAssertEqual(MediaKeys.step(0, up: false, fine: false), 0)
        // 눈금 사이 값은 가까운 눈금 기준 한 칸
        XCTAssertEqual(MediaKeys.step(0.52, up: true, fine: false), 0.5625)
    }

    func testVolumeEventShape() {
        XCTAssertEqual(VolumeEvent.make(volume: 0.5, muted: false).title, "볼륨 50%")
        XCTAssertEqual(VolumeEvent.make(volume: 0.5, muted: true).title, "음소거")
        XCTAssertEqual(VolumeEvent.make(volume: 0, muted: false).progress, 0)
    }

    func testSettingDefaultsOff() throws {
        XCTAssertFalse(IslandSettings.Values().replaceSystemHUD)
        let old = try JSONDecoder().decode(IslandSettings.Values.self, from: Data(#"{"layoutVersion":3}"#.utf8))
        XCTAssertFalse(old.replaceSystemHUD)
    }
}
