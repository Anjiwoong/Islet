import AppKit
import CoreAudio
import AudioToolbox
import CoreBluetooth
import IOBluetooth
import IsletCore

/// 블루투스 기기(AirPods 등) 연결·해제.
///
/// 주의: 블루투스 권한이 아직 결정되지 않은 상태에서 메인 스레드에서 IOBluetooth 알림을 등록하면,
/// IOBluetooth 가 권한 응답(메인 큐로 옴)을 기다리며 메인 스레드를 막아 앱 전체가 멈춘다.
/// 그래서 권한이 '허용'일 때만 등록하고, 미결정이면 CoreBluetooth 로 권한을 비동기로 요청한 뒤 허용되면 등록한다.
@MainActor
final class BluetoothMonitor: NSObject, CBCentralManagerDelegate {
    var onEvent: ((IsletEvent) -> Void)?
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [IOBluetoothUserNotification] = []
    private var authorizationRequester: CBCentralManager?
    private var wantsRunning = false
    /// 등록 직후 이미 연결된 기기들에 대해서도 연결 알림이 오므로 잠시 무시한다.
    private var quietUntil = Date.distantPast

    func start() {
        wantsRunning = true
        switch CBManager.authorization {
        case .allowedAlways:
            register()
        case .notDetermined:
            // 권한 요청 대화상자를 띄우고, 결과는 centralManagerDidUpdateState 로 받는다 (메인 스레드를 막지 않음).
            if authorizationRequester == nil {
                authorizationRequester = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            }
        default:
            break // 거부·제한: 블루투스 이벤트 없이 동작
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard CBManager.authorization != .notDetermined else { return }
            authorizationRequester = nil
            if wantsRunning && CBManager.authorization == .allowedAlways { register() }
        }
    }

    private func register() {
        guard connectNotification == nil else { return }
        quietUntil = Date().addingTimeInterval(2)
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
    }

    func stop() {
        wantsRunning = false
        authorizationRequester = nil
        connectNotification?.unregister()
        connectNotification = nil
        disconnectNotifications.forEach { $0.unregister() }
        disconnectNotifications.removeAll()
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let n = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:))) {
            disconnectNotifications.append(n)
        }
        guard Date() > quietUntil else { return }
        onEvent?(IsletEvent(kind: .bluetooth, symbol: Self.symbol(for: device), title: device.name ?? "블루투스 기기", detail: "연결됨"))
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        disconnectNotifications.removeAll { $0 === notification }
        onEvent?(IsletEvent(kind: .bluetooth, symbol: Self.symbol(for: device), title: device.name ?? "블루투스 기기", detail: "연결 해제됨"))
    }

    private static func symbol(for device: IOBluetoothDevice) -> String {
        let name = (device.name ?? "").lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("keyboard") { return "keyboard" }
        if name.contains("mouse") { return "magicmouse" }
        if name.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        return device.deviceClassMajor == kBluetoothDeviceClassMajorAudio ? "headphones" : "dot.radiowaves.left.and.right"
    }
}

/// 기본 출력 장치의 볼륨·음소거 변경.
@MainActor
final class VolumeMonitor {
    var onEvent: ((IsletEvent) -> Void)?
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var listening = false
    private let queue = DispatchQueue.main
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.emit() }
    }
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.rebind() }
    }

    private static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    func start() {
        guard !listening else { return }
        listening = true
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, queue, deviceListener)
        bind()
    }

    func stop() {
        guard listening else { return }
        listening = false
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, queue, deviceListener)
        unbind()
    }

    private func rebind() { unbind(); bind() }

    private func bind() {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, 0, nil, &size, &id) == noErr else { return }
        device = id
        AudioObjectAddPropertyListenerBlock(device, &Self.volumeAddress, queue, volumeListener)
        AudioObjectAddPropertyListenerBlock(device, &Self.muteAddress, queue, volumeListener)
    }

    private func unbind() {
        guard device != kAudioObjectUnknown else { return }
        AudioObjectRemovePropertyListenerBlock(device, &Self.volumeAddress, queue, volumeListener)
        AudioObjectRemovePropertyListenerBlock(device, &Self.muteAddress, queue, volumeListener)
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func emit() {
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &Self.volumeAddress, 0, nil, &size, &volume) == noErr else { return }
        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(device, &Self.muteAddress, 0, nil, &size, &muted)
        let percent = Int((volume * 100).rounded())
        let isMuted = muted != 0 || percent == 0
        let symbol = isMuted ? "speaker.slash.fill" : percent < 34 ? "speaker.wave.1.fill" : percent < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        onEvent?(IsletEvent(kind: .volume, symbol: symbol, title: isMuted ? "음소거" : "볼륨 \(percent)%",
                            progress: isMuted ? 0 : Double(volume)))
    }
}

/// 내장 디스플레이 밝기. 변경 알림 공개 API 가 없어 비공개 DisplayServices 함수를 0.3초마다 읽는다.
@MainActor
final class BrightnessMonitor {
    var onEvent: ((IsletEvent) -> Void)?
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private static let getBrightness: GetBrightness? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: GetBrightness.self)
    }()

    static var isAvailable: Bool { getBrightness != nil }

    private var timer: Timer?
    private var last: Float?

    func start() {
        guard timer == nil, Self.getBrightness != nil else { return }
        last = read()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private func read() -> Float? {
        guard let fn = Self.getBrightness, let display = builtInDisplay() else { return nil }
        var value: Float = 0
        return fn(display, &value) == 0 ? value : nil
    }

    private func poll() {
        guard let value = read() else { return }
        defer { last = value }
        guard let last, abs(value - last) > 0.004 else { return }
        onEvent?(IsletEvent(kind: .brightness, symbol: value < 0.5 ? "sun.min.fill" : "sun.max.fill",
                            title: "밝기 \(Int((value * 100).rounded()))%", progress: Double(value)))
    }
}
