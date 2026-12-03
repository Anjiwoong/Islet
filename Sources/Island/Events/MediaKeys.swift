import AppKit
import CoreAudio
import AudioToolbox
import IsletCore

/// 볼륨·밝기 키 (NX_SYSDEFINED 보조 키) 판별과 처리 결정 (순수 로직 — 테스트 대상).
enum MediaKeys {
    enum Key: Equatable {
        case volumeUp, volumeDown, mute, brightnessUp, brightnessDown

        var isVolume: Bool { self == .volumeUp || self == .volumeDown || self == .mute }
    }

    struct Press: Equatable {
        var key: Key
        var isDown: Bool
        /// ⇧⌥ 와 함께 누르면 4분의 1 단계.
        var fine: Bool
        /// ⌥ 만 누른 채면 시스템이 소리·디스플레이 설정을 여는 동작이라 건드리지 않는다.
        var optionOnly: Bool
    }

    /// 지금 직접 처리할 수 있는지 (메인에서 계산해 탭 스레드에 넘겨 둔 값 + 누를 때의 마우스 화면).
    struct Capabilities: Equatable {
        /// 아일랜드가 날개를 보여 줄 수 있는지 (전체 화면·펼침·이벤트 끔이면 false).
        var islandCanShowVolume = false
        var islandCanShowBrightness = false
        /// 기본 출력 장치의 볼륨을 바꿀 수 있는지 (볼륨 조절이 없는 장치는 false).
        var volumeSettable = false
        var muteSettable = false
        /// 밝기 바꾸기 함수가 있고 내장 디스플레이가 켜져 있는지.
        var brightnessSettable = false
    }

    enum Decision: Equatable {
        /// 시스템 동작 그대로 (기본 표시가 뜸).
        case pass
        /// 삼키기만 (직접 처리한 키의 keyUp).
        case swallow
        /// 삼키고 직접 바꾼다.
        case handle(Press)
    }

    /// NX_SUBTYPE_AUX_CONTROL_BUTTONS
    static let auxControlSubtype = 8
    /// NX_KEYTYPE_*
    static let keyTypes: [Int: Key] = [0: .volumeUp, 1: .volumeDown, 7: .mute, 2: .brightnessUp, 3: .brightnessDown]

    static func press(subtype: Int, data1: Int, flags: NSEvent.ModifierFlags) -> Press? {
        guard subtype == auxControlSubtype, let key = keyTypes[(data1 & 0xFFFF_0000) >> 16] else { return nil }
        let state = (data1 & 0xFF00) >> 8
        guard state == 0x0A || state == 0x0B else { return nil }
        let mods = flags.intersection([.shift, .option, .command, .control])
        return Press(key: key, isDown: state == 0x0A, fine: mods == [.shift, .option], optionOnly: mods == .option)
    }

    /// - Parameter cursorOnBuiltIn: 마우스가 내장 디스플레이에 있는지 (외장 모니터 밝기는 시스템에 맡긴다).
    static func decide(_ press: Press, capabilities c: Capabilities, cursorOnBuiltIn: Bool) -> Decision {
        guard !press.optionOnly else { return .pass }
        let canHandle: Bool
        switch press.key {
        case .volumeUp, .volumeDown: canHandle = c.islandCanShowVolume && c.volumeSettable
        case .mute: canHandle = c.islandCanShowVolume && c.muteSettable
        case .brightnessUp, .brightnessDown: canHandle = c.islandCanShowBrightness && c.brightnessSettable && cursorOnBuiltIn
        }
        guard canHandle else { return .pass }
        return press.isDown ? .handle(press) : .swallow
    }

    /// 한 단계(1/16, ⇧⌥ 면 1/64) 올리거나 내린 값. 단계 눈금에 맞추고 0...1 로 자른다.
    static func step(_ value: Float, up: Bool, fine: Bool) -> Float {
        let divisions: Float = fine ? 64 : 16
        let current = (value * divisions).rounded()
        // 눈금 사이에 있던 값은 가까운 눈금 기준으로 한 칸.
        let next = up ? current + 1 : current - 1
        return min(max(next / divisions, 0), 1)
    }
}

/// 볼륨·밝기 키 가로채기 탭. 전용 스레드의 런루프에서 돈다 (⌘Tab 탭과 같은 방식: 모든 보조 키가 이 콜백을 거치므로
/// 메인 스레드가 잠깐 멈춰도 키 입력이 늦어지지 않게). 콜백은 순수 판단과 잠금으로 보호한 값만 읽고, 실제 변경은 메인 큐로 넘긴다.
final class MediaKeyTap: @unchecked Sendable {
    /// 직접 처리할 키 (메인 스레드에서 불린다).
    var onPress: (@MainActor (MediaKeys.Press) -> Void)?

    private let lock = NSLock()
    private var capabilities = MediaKeys.Capabilities()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    var isRunning: Bool { lock.withLock { tap != nil } }

    func setCapabilities(_ value: MediaKeys.Capabilities) { lock.withLock { capabilities = value } }

    /// 탭 생성. 손쉬운 사용 권한이 없으면 false (시스템 동작 그대로).
    func start() -> Bool {
        guard !isRunning else { return true }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else { ready.signal(); return }
            self.runTapLoop(ready: ready)
        }
        thread.name = "Islet.MediaKeyTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return isRunning
    }

    func stop() {
        let (tap, runLoop): (CFMachPort?, CFRunLoop?) = lock.withLock {
            defer { self.tap = nil; self.runLoop = nil }
            return (self.tap, self.runLoop)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    /// NX_SYSDEFINED
    private static let systemDefinedType: UInt32 = 14

    private func runTapLoop(ready: DispatchSemaphore) {
        let mask = CGEventMask(1) << CGEventMask(Self.systemDefinedType)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
            },
            userInfo: refcon) else {
            ready.signal()
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let loop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(loop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        lock.withLock {
            self.tap = tap
            self.runLoop = loop
        }
        ready.signal()
        CFRunLoopRun()
        CFRunLoopRemoveSource(loop, source, .commonModes)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = lock.withLock({ self.tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == Self.systemDefinedType, let ns = NSEvent(cgEvent: event),
              let press = MediaKeys.press(subtype: Int(ns.subtype.rawValue), data1: ns.data1, flags: ns.modifierFlags) else {
            return Unmanaged.passUnretained(event)
        }
        let onBuiltIn = press.key.isVolume ? false : Self.isBuiltIn(at: event.location)
        let decision = MediaKeys.decide(press, capabilities: lock.withLock { capabilities }, cursorOnBuiltIn: onBuiltIn)
        switch decision {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .handle(let press):
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onPress?(press) }
            }
            return nil
        }
    }

    /// 이 위치(전역 좌표, 왼쪽 위 기준)가 내장 디스플레이 위인지.
    private static func isBuiltIn(at point: CGPoint) -> Bool {
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else { return false }
        return CGDisplayIsBuiltin(display) != 0
    }
}

/// 기본 출력 장치 볼륨 읽고 쓰기.
enum OutputVolume {
    static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    static func defaultDevice() -> AudioObjectID? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    static func isSettable(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    static func volume(_ device: AudioObjectID) -> Float? {
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    static func setVolume(_ device: AudioObjectID, _ value: Float) -> Bool {
        var value = Float32(value)
        return AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    static func isMuted(_ device: AudioObjectID) -> Bool {
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &value) == noErr && value != 0
    }

    @discardableResult
    static func setMuted(_ device: AudioObjectID, _ muted: Bool) -> Bool {
        var value = UInt32(muted ? 1 : 0)
        return AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }
}

/// 내장 디스플레이 밝기 바꾸기 (비공개 DisplayServices, 없으면 시스템에 맡긴다).
enum DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getter: Get? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
    private static let setter: SetFn? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }

    static var isAvailable: Bool { getter != nil && setter != nil }

    static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 }
    }

    static func get(_ display: CGDirectDisplayID) -> Float? {
        guard let getter else { return nil }
        var value: Float = 0
        return getter(display, &value) == 0 ? value : nil
    }

    static func set(_ display: CGDirectDisplayID, _ value: Float) -> Bool {
        setter?(display, value) == 0
    }
}

/// 볼륨·밝기 키를 가로채 직접 바꾸고 아일랜드 날개로만 보여 준다 (선택 기능, 기본 꺼짐).
///
/// 직접 처리하지 못하는 경우(볼륨 조절이 없는 출력 장치, 외장 모니터 위의 밝기, 아일랜드가 날개를 못 띄우는 전체 화면·펼침,
/// 그 이벤트 표시를 끈 경우, ⌥ 만 누른 채 누르기)는 키를 그대로 시스템에 넘겨 기본 표시가 뜬다.
@MainActor
final class MediaKeyController {
    /// 직접 바꾼 뒤 보여 줄 이벤트 (볼륨이 그대로라 변경 알림이 오지 않을 때, 밝기).
    var onEvent: ((IsletEvent) -> Void)?
    /// 밝기를 직접 바꿨을 때 (밝기 감시의 기준값을 맞추도록).
    var onBrightnessSet: ((Float) -> Void)?
    /// 아일랜드가 이 종류를 지금 보여 줄 수 있는지.
    var canShow: (IsletEvent.Kind) -> Bool = { _ in false }

    private let tap = MediaKeyTap()
    private var enabled = false
    private var retryTimer: Timer?
    private var device: AudioObjectID?
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.refresh() }
    }
    private var listening = false
    private var observers: [NSObjectProtocol] = []

    var isActive: Bool { tap.isRunning }

    init() {
        tap.onPress = { [weak self] press in self?.handle(press) }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else { refresh(); return }
        self.enabled = enabled
        if enabled { start() } else { stop() }
    }

    private func start() {
        if !listening {
            listening = true
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &OutputVolume.defaultDeviceAddress, .main, deviceListener)
            observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                    object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
        attach()
    }

    /// 손쉬운 사용 권한이 생기면 3초 안에 붙는다.
    private func attach() {
        if Permission.accessibility.isGranted && tap.start() {
            retryTimer?.invalidate(); retryTimer = nil
            return
        }
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.enabled, !self.tap.isRunning else { return }
                self.attach()
            }
        }
    }

    private func stop() {
        tap.stop()
        retryTimer?.invalidate(); retryTimer = nil
        if listening {
            listening = false
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &OutputVolume.defaultDeviceAddress, .main, deviceListener)
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    /// 출력 장치·화면 구성·아일랜드 상태가 바뀌면 탭이 볼 판단 값을 다시 계산한다.
    func refresh() {
        guard enabled else { return }
        device = OutputVolume.defaultDevice()
        var c = MediaKeys.Capabilities()
        c.islandCanShowVolume = canShow(.volume)
        c.islandCanShowBrightness = canShow(.brightness)
        if let device {
            c.volumeSettable = OutputVolume.isSettable(device, OutputVolume.volumeAddress)
            c.muteSettable = OutputVolume.isSettable(device, OutputVolume.muteAddress)
        }
        c.brightnessSettable = DisplayBrightness.isAvailable && DisplayBrightness.builtInDisplay() != nil
        tap.setCapabilities(c)
    }

    private func handle(_ press: MediaKeys.Press) {
        switch press.key {
        case .volumeUp, .volumeDown, .mute: changeVolume(press)
        case .brightnessUp, .brightnessDown: changeBrightness(press)
        }
    }

    private func changeVolume(_ press: MediaKeys.Press) {
        guard let device = device ?? OutputVolume.defaultDevice() else { return }
        let before = OutputVolume.volume(device) ?? 0
        let wasMuted = OutputVolume.isMuted(device)
        var after = before
        var muted = wasMuted
        switch press.key {
        case .mute:
            muted.toggle()
            OutputVolume.setMuted(device, muted)
        default:
            // 음소거 중에 올리면 음소거를 풀고, 내리면 음소거 그대로 값만 내린다 (시스템과 같게).
            after = MediaKeys.step(before, up: press.key == .volumeUp, fine: press.fine)
            if press.key == .volumeUp, wasMuted, OutputVolume.isSettable(device, OutputVolume.muteAddress) {
                OutputVolume.setMuted(device, false)
                muted = false
            }
            if after != before { OutputVolume.setVolume(device, after) }
        }
        // 값이 그대로면(맨 끝에서 더 누름) 장치 변경 알림이 오지 않으므로 직접 보여 준다.
        if after == before && muted == wasMuted {
            onEvent?(VolumeEvent.make(volume: after, muted: muted))
        }
    }

    private func changeBrightness(_ press: MediaKeys.Press) {
        guard let display = DisplayBrightness.builtInDisplay(), let before = DisplayBrightness.get(display) else { return }
        let after = MediaKeys.step(before, up: press.key == .brightnessUp, fine: press.fine)
        if after != before { _ = DisplayBrightness.set(display, after) }
        let value = DisplayBrightness.get(display) ?? after
        onBrightnessSet?(value)
        onEvent?(IsletEvent(kind: .brightness, symbol: value < 0.5 ? "sun.min.fill" : "sun.max.fill",
                            title: "밝기 \(Int((value * 100).rounded()))%", progress: Double(value)))
    }
}

/// 볼륨 이벤트 모양 (볼륨 감시와 키 처리가 함께 쓴다).
enum VolumeEvent {
    static func make(volume: Float, muted: Bool) -> IsletEvent {
        let percent = Int((volume * 100).rounded())
        let isMuted = muted || percent == 0
        let symbol = isMuted ? "speaker.slash.fill" : percent < 34 ? "speaker.wave.1.fill" : percent < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        return IsletEvent(kind: .volume, symbol: symbol, title: isMuted ? "음소거" : "볼륨 \(percent)%", progress: isMuted ? 0 : Double(volume))
    }
}
