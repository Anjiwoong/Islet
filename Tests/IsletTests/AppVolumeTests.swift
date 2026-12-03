import AudioToolbox
import XCTest
@testable import AppVolume
@testable import IsletCore

final class AppVolumeTests: XCTestCase {
    func testEffectiveGain() {
        XCTAssertNil(AppVolumeModel.effectiveGain(volume: 1, muted: false)) // 100% 면 탭 없음
        XCTAssertEqual(AppVolumeModel.effectiveGain(volume: 0.3, muted: false), 0.3)
        XCTAssertEqual(AppVolumeModel.effectiveGain(volume: 1, muted: true), 0)
        XCTAssertEqual(AppVolumeModel.effectiveGain(volume: 0.5, muted: true), 0)
    }

    func testUsesDefaultOutputDeviceNotSystemEffects() {
        XCTAssertEqual(CoreAudioHelper.defaultOutputSelector, kAudioHardwarePropertyDefaultOutputDevice)
        XCTAssertNotEqual(CoreAudioHelper.defaultOutputSelector, kAudioHardwarePropertyDefaultSystemOutputDevice)
    }

    func testRebuildWhenDefaultOutputChanges() {
        // 스피커(41)로 묶인 탭이 있는데 기본 출력이 이어폰(77)으로 바뀌었다.
        XCTAssertTrue(AppVolumeModel.needsRebuild(tapDevices: [41, 41], currentDefault: 77))
        XCTAssertTrue(AppVolumeModel.needsRebuild(tapDevices: [77, 41], currentDefault: 77))
        XCTAssertFalse(AppVolumeModel.needsRebuild(tapDevices: [77], currentDefault: 77))
        XCTAssertFalse(AppVolumeModel.needsRebuild(tapDevices: [], currentDefault: 77))
        // 기본 출력 장치를 못 읽으면(장치 전환 중) 다시 만들지 않는다.
        XCTAssertFalse(AppVolumeModel.needsRebuild(tapDevices: [41], currentDefault: AudioDeviceID(kAudioObjectUnknown)))
    }

    func testOuterAppPath() {
        XCTAssertEqual(AppVolumeModel.outerAppPath(of: "/Applications/Music.app"), "/Applications/Music.app")
        XCTAssertEqual(AppVolumeModel.outerAppPath(of: "/Applications/Browser.app/Contents/Frameworks/Helper (Renderer).app/Contents/MacOS/Helper"),
                       "/Applications/Browser.app")
        XCTAssertNil(AppVolumeModel.outerAppPath(of: "/usr/sbin/coreaudiod"))
    }

    func testRenderScalesInputIntoOutput() {
        let frames = 4
        let input = AudioBufferList.allocate(maximumBuffers: 1)
        let output = AudioBufferList.allocate(maximumBuffers: 1)
        defer { free(input.unsafeMutablePointer); free(output.unsafeMutablePointer) }
        let inData = UnsafeMutablePointer<Float>.allocate(capacity: frames * 2)
        let outData = UnsafeMutablePointer<Float>.allocate(capacity: frames * 2)
        defer { inData.deallocate(); outData.deallocate() }
        for i in 0..<(frames * 2) { inData[i] = i % 2 == 0 ? 0.5 : -0.8; outData[i] = 9 }
        input[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(frames * 2 * 4), mData: inData)
        output[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(frames * 2 * 4), mData: outData)
        let peak = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        peak.initialize(to: 0)
        defer { peak.deallocate() }
        AudioProcessTap.render(input: UnsafePointer(input.unsafeMutablePointer), output: output.unsafeMutablePointer, gain: 0.25, peak: peak)
        XCTAssertEqual(outData[0], 0.125, accuracy: 1e-6)
        XCTAssertEqual(outData[1], -0.2, accuracy: 1e-6)
        XCTAssertEqual(peak.pointee, 0.8, accuracy: 1e-6)
        AudioProcessTap.render(input: UnsafePointer(input.unsafeMutablePointer), output: output.unsafeMutablePointer, gain: 0, peak: peak)
        XCTAssertEqual(outData[3], 0)
    }

    @MainActor func testAppVolumeTileOffByDefault() {
        let store = QuickLayoutStore(defaults: UserDefaults(suiteName: "islet.test.av.\(UUID().uuidString)")!)
        XCTAssertFalse(store.values.panelTiles.isEnabled(.appVolume))
        XCTAssertTrue(store.values.panelTiles.entries.map(\.id).contains(.appVolume))
    }
}
