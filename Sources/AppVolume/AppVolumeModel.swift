import AppKit
import CoreAudio
import IsletCore
import SwiftUI

/// 앱별 볼륨 상태. 소리를 내는 앱 목록을 보여 주고, 앱마다 볼륨·음소거를 정하면 그 앱에만 프로세스 탭을 건다.
///
/// 목록은 보는 화면이 열려 있을 때만 1초마다 새로 읽고, 볼륨을 바꾼 앱이 있을 때만 2초마다 새 오디오 프로세스에
/// 탭을 다시 맞춘다. 모두 100%·음소거 해제로 돌리면 탭을 모두 없애 원래 소리 경로로 돌아간다.
/// 탭은 만들 때의 기본 출력 장치로 묶이므로, 기본 출력 장치가 바뀌거나(이어폰 연결 등) 잠자기에서 깨면
/// 살아 있는 탭을 모두 새 장치로 다시 만든다.
/// 설정은 이번 실행 동안만 유지한다 (다시 시작하면 모두 100%).
@MainActor
public final class AppVolumeModel: ObservableObject {
    public struct App: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let bundleIdentifier: String?
        public let appPath: String
        public var processObjectIDs: [AudioObjectID]
        public var isPlaying: Bool
    }

    @Published public private(set) var apps: [App] = []
    @Published public private(set) var volumes: [String: Float] = [:]
    @Published public private(set) var muted: Set<String> = []
    @Published public private(set) var lastError: String?
    /// 탭을 건 앱 중 소리가 하나도 안 들어오는 앱 (권한이 없을 때 이렇게 보인다).
    @Published public private(set) var silentTaps: Set<String> = []

    private var taps: [String: AudioProcessTap] = [:]
    private var watchers = 0
    private var listTimer: Timer?
    private var tapTimer: Timer?
    private var tapStarted: [String: Date] = [:]
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var wakeObserver: NSObjectProtocol?
    private static var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: CoreAudioHelper.defaultOutputSelector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    public init() {}

    public var hasAdjustments: Bool { !taps.isEmpty }

    public func volume(of id: String) -> Float { volumes[id] ?? 1 }
    public func isMuted(_ id: String) -> Bool { muted.contains(id) }

    // MARK: 보는 동안만 목록 갱신

    public func retain() {
        watchers += 1
        guard listTimer == nil else { return }
        refresh()
        listTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    public func release() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        listTimer?.invalidate()
        listTimer = nil
    }

    // MARK: 바꾸기

    public func setVolume(_ value: Float, for id: String) {
        volumes[id] = max(0, min(1, value))
        apply(id)
    }

    public func toggleMute(_ id: String) {
        if muted.contains(id) { muted.remove(id) } else { muted.insert(id) }
        apply(id)
    }

    /// 모두 100% · 음소거 해제 (탭 모두 없앰).
    public func resetAll() {
        volumes.removeAll()
        muted.removeAll()
        for (_, tap) in taps { tap.stop() }
        taps.removeAll()
        tapStarted.removeAll()
        silentTaps.removeAll()
        updateTapTimer()
    }

    /// 앱 종료 시: 탭을 모두 없앤다.
    public func stopAll() { resetAll() }

    /// 앱에 지금 볼륨을 적용: 100%·음소거 해제면 탭을 없애고, 아니면 탭을 만들거나 볼륨만 바꾼다.
    private func apply(_ id: String) {
        let gain = Self.effectiveGain(volume: volume(of: id), muted: isMuted(id))
        if gain == nil {
            taps.removeValue(forKey: id)?.stop()
            tapStarted[id] = nil
            silentTaps.remove(id)
        } else if let gain {
            let processes = apps.first { $0.id == id }?.processObjectIDs ?? []
            if let tap = taps[id], tap.processObjectIDs == processes {
                tap.volume = gain
            } else if !processes.isEmpty {
                taps.removeValue(forKey: id)?.stop()
                let tap = AudioProcessTap(processObjectIDs: processes, volume: gain)
                do {
                    try tap.start()
                    taps[id] = tap
                    tapStarted[id] = Date()
                    lastError = nil
                    IsletLog.appVolume.info("\(id, privacy: .private) 탭 시작 (프로세스 \(processes.count)개, 볼륨 \(gain))")
                } catch {
                    lastError = "\(error)"
                    IsletLog.appVolume.error("\(id, privacy: .private) 탭 실패: \(String(describing: error), privacy: .public)")
                }
            }
        }
        updateTapTimer()
    }

    /// 볼륨·음소거 → 탭에 쓸 배율 (nil = 탭 필요 없음, 순수 — 테스트 대상).
    nonisolated static func effectiveGain(volume: Float, muted: Bool) -> Float? {
        if muted { return 0 }
        return abs(volume - 1) < 0.005 ? nil : volume
    }

    private func updateTapTimer() {
        if taps.isEmpty && volumes.allSatisfy({ abs($0.value - 1) < 0.005 }) && muted.isEmpty {
            tapTimer?.invalidate(); tapTimer = nil
            stopWatchingOutput()
        } else if tapTimer == nil {
            tapTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.maintainTaps() }
            }
            startWatchingOutput()
        }
    }

    // MARK: 출력 장치 변경 · 잠자기

    /// 탭이 있는 동안만: 기본 출력 장치 변경과 잠자기에서 깨어남을 듣는다.
    private func startWatchingOutput() {
        if deviceListener == nil {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.rebuildTaps(reason: "기본 출력 장치 변경") }
            }
            if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, .main, listener) == noErr {
                deviceListener = listener
            }
        }
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rebuildTaps(reason: "잠자기에서 깨어남") }
            }
        }
    }

    private func stopWatchingOutput() {
        if let deviceListener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, .main, deviceListener)
        }
        deviceListener = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    /// 살아 있는 탭을 모두 없애고 지금 기본 출력 장치로 다시 만든다.
    private func rebuildTaps(reason: String) {
        guard !taps.isEmpty else { return }
        IsletLog.appVolume.info("\(reason, privacy: .public): 탭 \(self.taps.count)개 다시 만듦")
        let ids = Array(taps.keys)
        for id in ids {
            taps.removeValue(forKey: id)?.stop()
            tapStarted[id] = nil
        }
        silentTaps.removeAll()
        if listTimer == nil { refresh() }
        ids.forEach(apply)
    }

    /// 탭이 묶인 출력 장치가 지금 기본 출력 장치와 다르면 다시 만들어야 한다 (순수 — 테스트 대상).
    nonisolated static func needsRebuild(tapDevices: [AudioDeviceID], currentDefault: AudioDeviceID) -> Bool {
        currentDefault != kAudioObjectUnknown && tapDevices.contains { $0 != currentDefault }
    }

    /// 볼륨을 바꾼 앱의 오디오 프로세스가 바뀌었으면(새 탭·도우미 프로세스) 탭을 다시 맞춘다.
    private func maintainTaps() {
        // 장치 변경 알림을 놓쳤어도(예: 깨어난 직후 장치가 늦게 바뀜) 여기서 한 번 더 확인한다.
        if Self.needsRebuild(tapDevices: taps.values.map(\.outputDevice), currentDefault: CoreAudioHelper.defaultOutputDevice()) {
            rebuildTaps(reason: "출력 장치가 탭과 다름")
            return
        }
        if listTimer == nil { refresh() }
        for id in Set(volumes.keys).union(muted) { apply(id) }
        // 3초 넘게 소리가 전혀 안 들어온 탭: 권한이 없거나 그 앱이 조용하다.
        let now = Date()
        silentTaps = Set(taps.compactMap { id, tap in
            guard let started = tapStarted[id], now.timeIntervalSince(started) > 3,
                  apps.first(where: { $0.id == id })?.isPlaying == true, tap.recentPeak == 0 else { return nil }
            return id
        })
    }

    // MARK: 목록 읽기

    public func refresh() {
        let own = ProcessInfo.processInfo.processIdentifier
        var grouped: [String: App] = [:]
        for process in CoreAudioHelper.processes() where process.pid > 0 && process.pid != own {
            guard let path = NSRunningApplication(processIdentifier: process.pid)?.bundleURL?.path
                    ?? Self.executablePath(pid: process.pid) else { continue }
            // 앱 안의 도우미 프로세스는 바깥 앱으로 묶고, 앱이 아닌 명령(재생 도구 등)은 실행 파일 이름으로 보인다.
            let outer = Self.outerAppPath(of: path)
            guard outer != nil || process.isRunningOutput else { continue }
            let appPath = outer ?? path
            let bundle = outer.flatMap { Bundle(path: $0) }
            let id = bundle?.bundleIdentifier ?? appPath
            if id == Bundle.main.bundleIdentifier { continue }
            let name = outer != nil ? AppCatalog.displayName(URL(fileURLWithPath: appPath)) : URL(fileURLWithPath: path).lastPathComponent
            var app = grouped[id] ?? App(id: id, name: name,
                                         bundleIdentifier: bundle?.bundleIdentifier, appPath: appPath, processObjectIDs: [], isPlaying: false)
            app.processObjectIDs.append(process.objectID)
            app.isPlaying = app.isPlaying || process.isRunningOutput
            grouped[id] = app
        }
        // 재생 중인 앱 + 볼륨을 바꿔 둔 앱. 재생 중인 것 먼저, 그다음 이름순.
        let adjusted = Set(volumes.filter { abs($0.value - 1) > 0.005 }.keys).union(muted)
        let list = grouped.values
            .filter { $0.isPlaying || adjusted.contains($0.id) }
            .map { app -> App in var a = app; a.processObjectIDs.sort(); return a }
            .sorted { ($0.isPlaying ? 0 : 1, $0.name) < ($1.isPlaying ? 0 : 1, $1.name) }
        if list != apps { apps = list }
    }

    /// "/Applications/X.app/Contents/Frameworks/Helper.app/Contents/MacOS/h" → "/Applications/X.app" (가장 바깥 앱, 순수 — 테스트 대상).
    nonisolated static func outerAppPath(of path: String) -> String? {
        if let r = path.range(of: ".app/") { return String(path[..<r.lowerBound]) + ".app" }
        return path.hasSuffix(".app") ? path : nil
    }

    private nonisolated static func executablePath(pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(cString: buffer) : nil
    }
}
