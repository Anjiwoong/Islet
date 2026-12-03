import AppKit
import Carbon.HIToolbox
import CoreAudio
import CoreMediaIO
import SwiftUI
import IsletCore

// MARK: - 설정

@MainActor
public final class MicrophoneSettings: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        /// 전역 단축키로 입력 장치 음소거 켜고 끄기.
        public var enabled = true
        public var hotKey: KeyCombo? = MicrophoneSettings.defaultHotKey
        /// 꺼져 있는 동안 메뉴바 아이콘에 표시.
        public var showInMenuBar = true
        /// 앱이 마이크·카메라를 쓰기 시작하면 날개로 알리기.
        public var usageAlerts = false
        /// 음소거를 지원하지 않는 장치를 음량 0 으로 껐을 때 돌려놓을 음량과 그 장치.
        public var savedVolume: Float?
        public var savedDeviceUID: String?

        public init() {}

        // 새 항목이 생겨도 예전 저장값이 초기화되지 않도록 없는 키는 기본값으로 읽는다.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
            hotKey = c.contains(.hotKey) ? try c.decodeIfPresent(KeyCombo.self, forKey: .hotKey) : d.hotKey
            showInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? d.showInMenuBar
            usageAlerts = try c.decodeIfPresent(Bool.self, forKey: .usageAlerts) ?? d.usageAlerts
            savedVolume = try c.decodeIfPresent(Float.self, forKey: .savedVolume)
            savedDeviceUID = try c.decodeIfPresent(String.self, forKey: .savedDeviceUID)
        }
    }

    /// ⌃⌥⌘M — 창 최소화(⌘M)·다른 기본 단축키와 겹치지 않게.
    public nonisolated static let defaultHotKey = KeyCombo(keyCode: UInt32(kVK_ANSI_M), carbonModifiers: UInt32(cmdKey | optionKey | controlKey))

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?(oldValue)
        }
    }
    public var onChange: ((Values) -> Void)?
    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "microphone.v1") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = storage.load() ?? Values()
    }
}

// MARK: - 입력 장치 음소거

/// 기본 입력 장치의 음소거 상태를 읽고 바꾼다. 음소거 속성이 없으면 입력 음량 0 으로 대신한다.
@MainActor
public final class MicrophoneController: ObservableObject {
    @Published public private(set) var isMuted = false
    @Published public private(set) var deviceName: String?
    @Published public private(set) var method: MicMuteMethod = .unsupported
    public var onStateChange: () -> Void = {}

    private let settings: MicrophoneSettings
    private var device: AudioDeviceID?
    /// 사용자가 단축키로 끈 상태인지: 기본 입력 장치가 바뀌어도 새 장치를 끈다.
    private var wantsMuted = false
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var listenedDevice: AudioDeviceID?

    init(settings: MicrophoneSettings) {
        self.settings = settings
    }

    func start() {
        guard systemListener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.defaultDeviceChanged() }
        }
        systemListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &AudioInput.defaultInputAddress, .main, block)
        refresh()
        wantsMuted = isMuted
    }

    func stop() {
        if let systemListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &AudioInput.defaultInputAddress, .main, systemListener)
        }
        systemListener = nil
        listenDevice(nil)
    }

    public func toggle() {
        refresh()
        setMuted(!isMuted)
    }

    public func setMuted(_ muted: Bool) {
        guard let device else {
            post(title: "입력 장치 없음", detail: "연결된 마이크가 없습니다", symbol: "mic.slash")
            return
        }
        wantsMuted = muted
        apply(muted, to: device)
        refresh()
        if method == .unsupported {
            post(title: "끌 수 없는 장치", detail: deviceName.map { "\($0) 은 음소거·음량을 바꿀 수 없습니다" }, symbol: "mic.badge.xmark")
        } else {
            post(title: isMuted ? "마이크 꺼짐" : "마이크 켜짐", detail: deviceName, symbol: isMuted ? "mic.slash.fill" : "mic.fill")
        }
    }

    private func apply(_ muted: Bool, to device: AudioDeviceID) {
        let muteSettable = AudioInput.isSettable(device, AudioInput.muteAddress)
        let volumeSettable = AudioInput.isSettable(device, AudioInput.volumeAddress)
        let uid = AudioInput.uid(device)
        if muted {
            switch MicMute.method(muteSettable: muteSettable, volumeSettable: volumeSettable) {
            case .muteProperty:
                AudioInput.setMuted(device, true)
            case .volumeZero:
                if let current = AudioInput.volume(device), current > 0.001 {
                    settings.values.savedVolume = current
                    settings.values.savedDeviceUID = uid
                }
                AudioInput.setVolume(device, 0)
            case .unsupported:
                break
            }
        } else {
            if muteSettable { AudioInput.setMuted(device, false) }
            // 음량 0 으로 꺼 둔 장치(또는 음량이 0 인 장치)는 이전 음량으로.
            if volumeSettable, let current = AudioInput.volume(device), current <= 0.001 {
                let saved = settings.values.savedDeviceUID == uid ? settings.values.savedVolume : nil
                AudioInput.setVolume(device, MicMute.restoreVolume(saved: saved))
            }
        }
    }

    /// 기본 입력 장치가 바뀜: 끈 상태였으면 새 장치도 끈다.
    private func defaultDeviceChanged() {
        if wantsMuted, let device = AudioInput.defaultInputDevice() {
            apply(true, to: device)
        }
        refresh()
    }

    func refresh() {
        let device = AudioInput.defaultInputDevice()
        self.device = device
        listenDevice(device)
        let wasMuted = isMuted
        if let device {
            method = MicMute.method(muteSettable: AudioInput.isSettable(device, AudioInput.muteAddress),
                                    volumeSettable: AudioInput.isSettable(device, AudioInput.volumeAddress))
            deviceName = AudioInput.name(device)
            isMuted = MicMute.isMuted(muteValue: AudioInput.isMuted(device), volume: AudioInput.volume(device))
        } else {
            method = .unsupported
            deviceName = nil
            isMuted = false
        }
        if wasMuted != isMuted { onStateChange() }
    }

    /// 지금 장치의 음소거·음량을 다른 곳(시스템 설정 등)에서 바꿔도 따라간다.
    private func listenDevice(_ device: AudioDeviceID?) {
        guard device != listenedDevice else { return }
        if let old = listenedDevice, let deviceListener {
            AudioObjectRemovePropertyListenerBlock(old, &AudioInput.muteAddress, .main, deviceListener)
            AudioObjectRemovePropertyListenerBlock(old, &AudioInput.volumeAddress, .main, deviceListener)
        }
        listenedDevice = device
        deviceListener = nil
        guard let device else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refresh()
                self.wantsMuted = self.isMuted
            }
        }
        deviceListener = block
        var mute = AudioInput.muteAddress, volume = AudioInput.volumeAddress
        if AudioObjectHasProperty(device, &mute) { AudioObjectAddPropertyListenerBlock(device, &AudioInput.muteAddress, .main, block) }
        if AudioObjectHasProperty(device, &volume) { AudioObjectAddPropertyListenerBlock(device, &AudioInput.volumeAddress, .main, block) }
    }

    private func post(title: String, detail: String?, symbol: String) {
        IsletEvents.post(IsletEvent(kind: .microphone, symbol: symbol, title: title, detail: detail))
    }
}

// MARK: - 마이크·카메라 사용 알림

/// 어떤 앱이 마이크·카메라를 쓰기 시작하면 날개로 알린다. 소리·영상은 받지 않고 '사용 중' 상태만 본다 (권한 불필요).
@MainActor
final class UsageMonitor {
    var isMicMuted: () -> Bool = { false }
    private var tracker = UsageTracker()
    private var processListener: AudioObjectPropertyListenerBlock?
    private var processBlocks: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var cameraListener: CMIOObjectPropertyListenerBlock?
    private var cameraBlocks: [CMIOObjectID: CMIOObjectPropertyListenerBlock] = [:]
    private var cameraRunning = false
    private(set) var isRunning = false

    func start() {
        guard !isRunning else { return }
        isRunning = true
        tracker = UsageTracker()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.processesChanged() }
        }
        processListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &AudioInput.processListAddress, .main, block)
        processesChanged()

        let camera: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.camerasChanged() }
        }
        cameraListener = camera
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &CameraDevices.devicesAddress, .main, camera)
        camerasChanged()
        cameraRunning = CameraDevices.devices().contains(where: CameraDevices.isRunning)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        if let processListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &AudioInput.processListAddress, .main, processListener)
        }
        processListener = nil
        for (process, block) in processBlocks {
            AudioObjectRemovePropertyListenerBlock(process, &AudioInput.processInputAddress, .main, block)
        }
        processBlocks = [:]
        if let cameraListener {
            CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &CameraDevices.devicesAddress, .main, cameraListener)
        }
        cameraListener = nil
        for (device, block) in cameraBlocks {
            CMIOObjectRemovePropertyListenerBlock(device, &CameraDevices.runningAddress, .main, block)
        }
        cameraBlocks = [:]
    }

    /// 오디오 프로세스 목록이 바뀜 → 새 프로세스의 '입력 사용 중' 속성을 구독하고 다시 센다.
    private func processesChanged() {
        let processes = Set(AudioInput.objectList(kAudioHardwarePropertyProcessObjectList))
        for gone in Set(processBlocks.keys).subtracting(processes) {
            if let block = processBlocks.removeValue(forKey: gone) {
                AudioObjectRemovePropertyListenerBlock(gone, &AudioInput.processInputAddress, .main, block)
            }
        }
        for process in processes where processBlocks[process] == nil {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.inputUsageChanged() }
            }
            if AudioObjectAddPropertyListenerBlock(process, &AudioInput.processInputAddress, .main, block) == noErr {
                processBlocks[process] = block
            }
        }
        inputUsageChanged()
    }

    private func inputUsageChanged() {
        let own = ProcessInfo.processInfo.processIdentifier
        let using = AudioInput.processesUsingInput().filter { $0.key != own }
        let started = tracker.update(Set(using.keys), now: Date())
        // 한 앱의 여러 프로세스가 함께 시작하면 한 번만.
        var announced = Set<String>()
        for pid in started {
            let app = Self.owningApp(pid: pid, bundleID: using[pid] ?? nil)
            let key = app?.bundleIdentifier ?? "\(pid)"
            guard announced.insert(key).inserted else { continue }
            let name = app?.localizedName ?? "앱"
            IsletEvents.post(IsletEvent(kind: .microphone, symbol: "mic.fill", title: "마이크 사용 중",
                                        detail: isMicMuted() ? "\(name) · 마이크는 꺼져 있음" : name,
                                        appBundleIdentifier: app?.bundleIdentifier, duration: 3))
        }
    }

    /// 도우미 프로세스면 그 앱을 찾는다 (번들 ID 앞부분이 같은 보통 앱).
    private static func owningApp(pid: Int32, bundleID: String?) -> NSRunningApplication? {
        let running = NSRunningApplication(processIdentifier: pid)
        if let running, running.activationPolicy == .regular { return running }
        let ids = MicUsage.candidateBundleIDs(bundleID ?? running?.bundleIdentifier ?? "")
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for id in ids where !id.isEmpty {
            if let app = apps.first(where: { $0.bundleIdentifier == id }) { return app }
        }
        return running
    }

    private func camerasChanged() {
        let devices = Set(CameraDevices.devices())
        for gone in Set(cameraBlocks.keys).subtracting(devices) {
            if let block = cameraBlocks.removeValue(forKey: gone) {
                CMIOObjectRemovePropertyListenerBlock(gone, &CameraDevices.runningAddress, .main, block)
            }
        }
        for device in devices where cameraBlocks[device] == nil {
            let block: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.cameraUsageChanged() }
            }
            if CMIOObjectAddPropertyListenerBlock(device, &CameraDevices.runningAddress, .main, block) == noErr {
                cameraBlocks[device] = block
            }
        }
        cameraUsageChanged()
    }

    private func cameraUsageChanged() {
        let running = cameraBlocks.keys.contains(where: CameraDevices.isRunning)
        defer { cameraRunning = running }
        guard MicUsage.cameraStarted(previous: cameraRunning, current: running) else { return }
        IsletEvents.post(IsletEvent(kind: .microphone, symbol: "video.fill", title: "카메라 사용 중",
                                    detail: "어떤 앱이 카메라를 켰습니다", duration: 3))
    }
}

// MARK: - 기능

/// 마이크: 전역 단축키(기본 ⌃⌥⌘M)로 기본 입력 장치 음소거를 켜고 끄고, 상태를 날개·메뉴바 아이콘에 보인다.
/// 켜 두면 앱이 마이크·카메라를 쓰기 시작할 때 날개로 알린다.
@MainActor
public final class MicrophoneFeature: IsletFeature, ObservableObject {
    public let id = "microphone"
    public let title = "마이크"
    public let systemImage = "mic"
    public let settings = MicrophoneSettings()
    public let controller: MicrophoneController
    private let usage = UsageMonitor()
    private var hotKeyToken: HotKeyCenter.Token?
    @Published private(set) var hotKeyError: String?
    private var started = false

    public init() {
        controller = MicrophoneController(settings: settings)
    }

    /// 메뉴바 아이콘에 '마이크 꺼짐' 을 보일지.
    public var showsMutedStatus: Bool { settings.values.showInMenuBar && controller.isMuted }

    public func start() {
        started = true
        settings.onChange = { [weak self] old in self?.settingsChanged(old) }
        let tools = QuickTools.shared
        tools.onToggleMicMute = { [weak self] in self?.controller.toggle() }
        controller.onStateChange = { [weak self] in
            guard let self else { return }
            QuickTools.shared.micMuted = self.controller.isMuted
            IsletFeatureStatus.post()
        }
        usage.isMicMuted = { [weak self] in self?.controller.isMuted ?? false }
        controller.start()
        tools.micMuted = controller.isMuted
        registerHotKey()
        updateUsage()
        IsletFeatureStatus.post()
    }

    public func stop() {
        started = false
        if let hotKeyToken { HotKeyCenter.shared.unregister(hotKeyToken) }
        hotKeyToken = nil
        controller.stop()
        usage.stop()
    }

    public func makeSettingsView() -> AnyView {
        AnyView(MicrophoneSettingsView(feature: self, settings: settings, controller: controller))
    }

    private func settingsChanged(_ old: MicrophoneSettings.Values) {
        let v = settings.values
        if v.enabled != old.enabled || v.hotKey != old.hotKey { registerHotKey() }
        if v.usageAlerts != old.usageAlerts { updateUsage() }
        if v.showInMenuBar != old.showInMenuBar { IsletFeatureStatus.post() }
    }

    private func updateUsage() {
        if started && settings.values.usageAlerts { usage.start() } else { usage.stop() }
    }

    private func registerHotKey() {
        if let hotKeyToken { HotKeyCenter.shared.unregister(hotKeyToken) }
        hotKeyToken = nil
        hotKeyError = nil
        QuickTools.shared.micShortcut = settings.values.enabled ? settings.values.hotKey?.displayString ?? "" : ""
        guard started, settings.values.enabled, let combo = settings.values.hotKey else { return }
        switch HotKeyCenter.shared.register(combo, owner: title, handler: { [weak self] in self?.controller.toggle() }) {
        case .success(let token): hotKeyToken = token
        case .failure(.alreadyTaken): hotKeyError = "\(combo.displayString) 는 다른 곳에서 쓰고 있습니다."
        case .failure: hotKeyError = "단축키를 등록하지 못했습니다."
        }
    }
}

struct MicrophoneSettingsView: View {
    @ObservedObject var feature: MicrophoneFeature
    @ObservedObject var settings: MicrophoneSettings
    @ObservedObject var controller: MicrophoneController

    var body: some View {
        Form {
            Section {
                LabeledContent("지금 입력 장치") {
                    HStack(spacing: 8) {
                        Label(controller.deviceName ?? "없음", systemImage: controller.isMuted ? "mic.slash.fill" : "mic.fill")
                            .foregroundStyle(controller.isMuted ? .red : .primary)
                        Button(controller.isMuted ? "켜기" : "끄기") { controller.toggle() }
                            .disabled(controller.deviceName == nil || controller.method == .unsupported)
                    }
                }
                switch controller.method {
                case .volumeZero:
                    Text("이 장치는 음소거를 지원하지 않아, 끄면 입력 음량을 0 으로 낮추고 켜면 이전 음량으로 돌려놓습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                case .unsupported where controller.deviceName != nil:
                    Label("이 장치는 음소거도 입력 음량도 바꿀 수 없습니다.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                default:
                    EmptyView()
                }
            }
            Section {
                Toggle(isOn: $settings.values.enabled) {
                    Text("단축키로 마이크 끄고 켜기")
                    Text("어느 앱에서든 단축키를 누르면 시스템 입력 장치를 끄거나 켭니다. 노치 날개에 상태가 잠깐 보이고, 입력 장치를 바꿔도 꺼 둔 상태가 이어집니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.enabled {
                    LabeledContent("단축키") {
                        HStack {
                            ShortcutRecorder(combo: settings.values.hotKey, owner: feature.title) { settings.values.hotKey = $0 }
                            if settings.values.hotKey != MicrophoneSettings.defaultHotKey {
                                Button("기본값") { settings.values.hotKey = MicrophoneSettings.defaultHotKey }
                            }
                        }
                    }
                    if let error = feature.hotKeyError {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                    }
                }
                Toggle("꺼져 있는 동안 메뉴바 아이콘에 표시", isOn: $settings.values.showInMenuBar)
            }
            Section {
                Toggle(isOn: $settings.values.usageAlerts) {
                    Text("마이크·카메라 사용 알림")
                    Text("어떤 앱이 마이크나 카메라를 쓰기 시작하면 노치 날개로 알려 줍니다. 마이크는 어느 앱인지 함께 보이고, 카메라는 켜졌다는 것만 알립니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("소리나 영상을 받지 않고 장치의 '사용 중' 상태만 보므로 마이크·카메라 권한이 필요 없습니다. 메뉴바 패널·아일랜드 도구 탭에 '마이크' 타일을 켜 두면 눌러서도 끄고 켤 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
