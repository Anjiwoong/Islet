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
