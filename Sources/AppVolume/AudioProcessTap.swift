import AppKit
import AudioToolbox
import CoreAudio
import Foundation

/// Core Audio 의 오디오 프로세스 (소리를 내는 앱·도우미 프로세스) 한 개.
struct AudioProcess: Equatable, Sendable {
    let objectID: AudioObjectID
    let pid: pid_t
    let bundleIdentifier: String?
    let isRunningOutput: Bool
}

/// Core Audio 도우미 (macOS 14.2+ 프로세스 탭).
enum CoreAudioHelper {
    static func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, default value: T) -> T {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var result = value
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &result) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? result : value
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        let s = value.takeRetainedValue() as String
        return s.isEmpty ? nil : s
    }

    static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    /// 지금 오디오를 쓰는 모든 프로세스.
    static func processes() -> [AudioProcess] {
        objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).map { id in
            AudioProcess(objectID: id,
                         pid: property(id, kAudioProcessPropertyPID, default: pid_t(-1)),
                         bundleIdentifier: string(id, kAudioProcessPropertyBundleID),
                         isRunningOutput: property(id, kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0)
        }
    }

    /// 소리가 나가는 기본 출력 장치를 고르는 속성. '시스템 효과음 출력'(DefaultSystemOutputDevice)이 아니라
    /// 앱 소리가 나가는 기본 출력 장치를 써야, 효과음 출력을 따로 지정한 사람도 원래 장치로 나온다.
    static let defaultOutputSelector = kAudioHardwarePropertyDefaultOutputDevice

    static func defaultOutputDevice() -> AudioDeviceID {
        property(AudioObjectID(kAudioObjectSystemObject), defaultOutputSelector, default: AudioDeviceID(0))
    }

    static func deviceUID(_ device: AudioDeviceID) -> String? { string(device, kAudioDevicePropertyDeviceUID) }
}

/// 앱 하나의 소리를 가로채(원래 소리는 음소거) 볼륨을 곱해 기본 출력 장치로 다시 내보내는 탭.
///
/// CATapDescription(muteBehavior: mutedWhenTapped) 로 프로세스 탭을 만들고, 그 탭과 기본 출력 장치를 묶은
/// 비공개 통합 장치(aggregate device)에서 IOProc 로 입력(탭) × 볼륨 → 출력으로 복사한다.
/// 볼륨이 100% 이고 음소거가 아니면 탭을 만들지 않아 원래 경로 그대로 둔다.
final class AudioProcessTap: @unchecked Sendable {
    let processObjectIDs: [AudioObjectID]
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    /// 통합 장치를 만들 때 묶은 출력 장치 (기본 출력 장치가 바뀌면 탭을 다시 만든다).
    private(set) var outputDevice = AudioDeviceID(kAudioObjectUnknown)
    /// IOProc(실시간 스레드)이 읽는 값. Float 하나라 잠금 없이 써도 찢어지지 않는다.
    private let gain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    /// 탭이 실제로 소리를 받았는지 (권한이 없으면 0 만 들어온다).
    private let peak = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private(set) var isRunning = false

    enum TapError: Error, CustomStringConvertible {
        case unsupported, createTap(OSStatus), noOutputDevice, createAggregate(OSStatus), ioProc(OSStatus), start(OSStatus)
        var description: String {
            switch self {
            case .unsupported: "macOS 14.2 이상에서 쓸 수 있습니다"
            case .createTap(let s): "탭을 만들지 못함 (\(s))"
            case .noOutputDevice: "출력 장치 없음"
            case .createAggregate(let s): "통합 장치를 만들지 못함 (\(s))"
            case .ioProc(let s): "오디오 처리기를 만들지 못함 (\(s))"
            case .start(let s): "시작하지 못함 (\(s))"
            }
        }
    }

    init(processObjectIDs: [AudioObjectID], volume: Float) {
        self.processObjectIDs = processObjectIDs
        gain.initialize(to: volume)
        peak.initialize(to: 0)
    }

    deinit {
        stop()
        gain.deallocate()
        peak.deallocate()
    }

    var volume: Float {
        get { gain.pointee }
        set { gain.pointee = max(0, min(newValue, 2)) }
    }

    /// 최근에 받은 소리의 최대값 (0 이면 권한이 없거나 조용함).
    var recentPeak: Float { peak.pointee }

    func start() throws {
        guard !isRunning else { return }
        guard #available(macOS 14.2, *) else { throw TapError.unsupported }
        let description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.name = "Islet 앱별 볼륨"
        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { throw TapError.createTap(status) }
        tapID = tap

        let output = CoreAudioHelper.defaultOutputDevice()
        guard output != kAudioObjectUnknown, let outputUID = CoreAudioHelper.deviceUID(output) else { stop(); throw TapError.noOutputDevice }
        outputDevice = output
        let tapUID = description.uuid.uuidString
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Islet 앱별 볼륨",
            kAudioAggregateDeviceUIDKey: "com.islet.app-volume.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUID]],
        ]
        var aggregateDevice = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateDevice)
        guard status == noErr else { stop(); throw TapError.createAggregate(status) }
        aggregateID = aggregateDevice

        let gain = self.gain, peak = self.peak
        var proc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregateDevice, nil) { _, inputData, _, outputData, _ in
            Self.render(input: inputData, output: outputData, gain: gain.pointee, peak: peak)
        }
        guard status == noErr, let proc else { stop(); throw TapError.ioProc(status) }
        procID = proc
        status = AudioDeviceStart(aggregateDevice, proc)
        guard status == noErr else { stop(); throw TapError.start(status) }
        isRunning = true
    }

    /// 입력 버퍼(탭) → 출력 버퍼에 볼륨을 곱해 복사 (실시간 스레드). 채널 수가 다르면 겹치는 만큼만.
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, gain: Float,
                       peak: UnsafeMutablePointer<Float>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        var maxSample: Float = 0
        for (index, out) in outputs.enumerated() {
            guard let outData = out.mData else { continue }
            let outSamples = outData.assumingMemoryBound(to: Float.self)
            let outCount = Int(out.mDataByteSize) / MemoryLayout<Float>.size
            guard index < inputs.count, let inData = inputs[index].mData else {
                memset(outData, 0, Int(out.mDataByteSize))
                continue
            }
            let inSamples = inData.assumingMemoryBound(to: Float.self)
            let inCount = Int(inputs[index].mDataByteSize) / MemoryLayout<Float>.size
            let n = min(inCount, outCount)
            for i in 0..<n {
                let s = inSamples[i]
                maxSample = max(maxSample, abs(s))
                outSamples[i] = s * gain
            }
            if outCount > n { memset(outSamples + n, 0, (outCount - n) * MemoryLayout<Float>.size) }
        }
        // 천천히 줄어드는 최대값 (UI 에서 권한·소리 유무 판단).
        peak.pointee = max(maxSample, peak.pointee * 0.97)
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown, let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown, #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
        isRunning = false
    }
}
