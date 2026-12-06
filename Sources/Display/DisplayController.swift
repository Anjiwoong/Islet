import AppKit
import CoreGraphics
import IsletCore

/// 연결된 디스플레이 하나.
public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public var id: CGDirectDisplayID
    public var name: String
    public var isBuiltin: Bool
    public var isMain: Bool
    /// 합치고 정렬한 모드 목록.
    public var modes: [DisplayMode]
    public var current: DisplayMode?

    public init(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool, modes: [DisplayMode], current: DisplayMode?) {
        self.id = id
        self.name = name
        self.isBuiltin = isBuiltin
        self.isMain = isMain
        self.modes = modes
        self.current = current
    }

    public var defaultMode: DisplayMode? { DisplayModeCatalog.defaultMode(in: modes) }
    public var symbol: String { isBuiltin ? "laptopcomputer" : "display" }
}

/// 디스플레이 목록·모드를 읽고 바꾸는 실제 창구. 테스트에서는 가짜로 바꿔 끼운다.
@MainActor
public protocol DisplayBackend: AnyObject {
    /// 켜져 있는 디스플레이 (id, 이름, 내장 여부, 주 화면 여부).
    func activeDisplays() -> [(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool)]
    /// 그 디스플레이가 받아들이는 모든 모드 (HiDPI·저해상도 중복 포함, 합치기 전).
    func modes(for display: CGDirectDisplayID) -> [DisplayMode]
    func currentMode(for display: CGDirectDisplayID) -> DisplayMode?
    /// 모드를 바꾼다. 성공하면 true.
    /// `.session` 은 로그아웃·재시동하면 저장된 모드로 돌아가고, `.permanent` 는 시스템 설정에 저장한다.
    func setMode(_ mode: DisplayMode, for display: CGDirectDisplayID, persistence: DisplayModePersistence) -> Bool
    /// 디스플레이 연결·해제·모드 변경을 알려 줄 콜백 등록 (nil 이면 해제).
    func observeChanges(_ handler: (() -> Void)?)
}

/// 모드 변경을 어디까지 남길지.
public enum DisplayModePersistence: Sendable {
    /// 이번 로그인 동안만 (확인을 기다리는 동안 — 앱이 강제 종료돼도 재시동·로그아웃하면 저장된 모드로 돌아온다).
    case session
    /// 시스템 설정에 저장 ('유지' 를 눌렀을 때).
    case permanent
}

/// 바꾼 뒤 '유지/되돌리기' 를 기다리는 변경.
public struct PendingModeChange: Equatable, Sendable {
    public var displayID: CGDirectDisplayID
    public var displayName: String
    public var previous: DisplayMode
    public var applied: DisplayMode
    public var deadline: Date

    public func remaining(at date: Date) -> TimeInterval { max(0, deadline.timeIntervalSince(date)) }
}

/// 디스플레이별 해상도·HiDPI 전환. 바꾼 뒤 정해진 시간 안에 '유지' 를 누르지 않으면 원래 모드로 돌아간다.
///
/// 확인을 기다리는 동안은 이번 로그인 동안만(`.session`) 적용하고, '유지' 를 눌러야 시스템 설정에 저장(`.permanent`)한다.
/// 그래서 기다리는 중에 앱이 강제 종료돼도 저장된 모드는 그대로이고, 재시동·로그아웃하면 원래 모드로 돌아온다.
@MainActor
public final class DisplayController: ObservableObject {
    /// 응답이 없을 때 되돌리기까지 기다리는 시간.
    public nonisolated static let defaultConfirmTimeout: TimeInterval = 15

    @Published public private(set) var displays: [DisplayInfo] = []
    @Published public private(set) var pending: PendingModeChange?
    /// 마지막 실패 문구 (설정 화면 안내용).
    @Published public private(set) var lastError: String?

    /// 확인 창 띄우기·닫기 (기능이 연결).
    public var onPendingChange: ((PendingModeChange?) -> Void)?

    let backend: DisplayBackend
    let confirmTimeout: TimeInterval
    private let now: () -> Date
    private var revertTimer: Timer?
    private var reloadScheduled = false
    private var observing = false

    public init(backend: DisplayBackend? = nil, confirmTimeout: TimeInterval = DisplayController.defaultConfirmTimeout,
                now: @escaping () -> Date = Date.init) {
        self.backend = backend ?? CGDisplayBackend()
        self.confirmTimeout = confirmTimeout
        self.now = now
    }

    // MARK: 목록

    public func startObserving() {
        guard !observing else { return }
        observing = true
        backend.observeChanges { [weak self] in self?.scheduleReload() }
        reload()
    }

    public func stopObserving() {
        guard observing else { return }
        observing = false
        backend.observeChanges(nil)
    }

    /// 연결·해제가 한꺼번에 여러 번 오므로 잠깐 모아서 한 번만 다시 읽는다.
    func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated {
                self?.reloadScheduled = false
                self?.reload()
            }
        }
    }

    public func reload() {
        let list = backend.activeDisplays().map { d -> DisplayInfo in
            let current = backend.currentMode(for: d.id)
            return DisplayInfo(id: d.id, name: d.name, isBuiltin: d.isBuiltin, isMain: d.isMain,
                               modes: DisplayModeCatalog.merged(backend.modes(for: d.id), current: current),
                               current: current)
        }
        // 내장 화면 먼저, 그다음 주 화면, 나머지는 ID 순.
        displays = list.sorted { a, b in
            if a.isBuiltin != b.isBuiltin { return a.isBuiltin }
            if a.isMain != b.isMain { return a.isMain }
            return a.id < b.id
        }
        // 확인을 기다리던 디스플레이가 빠지면 되돌릴 곳이 없으니 기다림을 끝낸다.
        if let pending, !displays.contains(where: { $0.id == pending.displayID }) {
            finishPending()
        }
    }

    public func display(_ id: CGDirectDisplayID) -> DisplayInfo? {
        displays.first { $0.id == id }
    }

    /// 패널 타일 부제목: 주 화면(없으면 첫 화면)의 지금 모드.
    public var summary: String {
        let display = displays.first(where: \.isMain) ?? displays.first
        guard let mode = display?.current else { return "해상도 바꾸기" }
        return mode.isHiDPI ? "\(mode.resolutionText) · HiDPI" : mode.resolutionText
    }

    // MARK: 바꾸기

    /// 모드를 바꾸고 확인을 기다린다. 다른 변경을 확인 중이면 그것부터 유지로 정한다.
    @discardableResult
    public func apply(_ mode: DisplayMode, to displayID: CGDirectDisplayID) -> Bool {
        if pending != nil { keep() }
        guard let display = display(displayID), let previous = display.current else {
            lastError = "디스플레이를 찾지 못했습니다."
            return false
        }
        guard mode.modeID != previous.modeID else { return true }
        guard backend.setMode(mode, for: displayID, persistence: .session) else {
            lastError = "\(display.name) 의 해상도를 바꾸지 못했습니다."
            IsletLog.display.error("모드 변경 실패: \(display.name, privacy: .public) → \(mode.summary, privacy: .public)")
            reload()
            return false
        }
        lastError = nil
        let change = PendingModeChange(displayID: displayID, displayName: display.name, previous: previous,
                                       applied: mode, deadline: now().addingTimeInterval(confirmTimeout))
        pending = change
        revertTimer?.invalidate()
        let timer = Timer(timeInterval: confirmTimeout, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.revert() }
        }
        // 메뉴·모달이 열려 있어도 돌도록 common 모드에.
        RunLoop.main.add(timer, forMode: .common)
        revertTimer = timer
        reload()
        onPendingChange?(change)
        return true
    }

    /// 바꾼 모드를 유지한다 (시스템 설정에 저장).
    public func keep() {
        guard let change = pending else { return }
        finishPending()
        let target = DisplayModeCatalog.find(change.applied, in: backend.modes(for: change.displayID)) ?? change.applied
        if !backend.setMode(target, for: change.displayID, persistence: .permanent) {
            lastError = "\(change.displayName) 의 해상도를 저장하지 못했습니다. 다시 로그인하면 원래 해상도로 돌아갑니다."
            IsletLog.display.error("모드 저장 실패: \(change.displayName, privacy: .public)")
        }
        reload()
    }

    /// 원래 모드로 되돌린다 (시간 초과 때도 이 경로).
    public func revert() {
        guard let change = pending else { return }
        finishPending()
        let original = backend.modes(for: change.displayID)
        let target = DisplayModeCatalog.find(change.previous, in: original) ?? change.previous
        // 저장된 모드는 바꾸지 않았으므로 이번 로그인 동안만 되돌리면 된다.
        if !backend.setMode(target, for: change.displayID, persistence: .session) {
            lastError = "\(change.displayName) 을 원래 해상도로 되돌리지 못했습니다."
            IsletLog.display.error("되돌리기 실패: \(change.displayName, privacy: .public)")
        }
        reload()
    }

    private func finishPending() {
        revertTimer?.invalidate()
        revertTimer = nil
        pending = nil
        onPendingChange?(nil)
    }
}

// MARK: - CoreGraphics 백엔드

/// 공개 CoreGraphics API 로 디스플레이 모드를 읽고 바꾼다.
@MainActor
final class CGDisplayBackend: DisplayBackend {
    private var handler: (() -> Void)?
    private var registered = false

    /// HiDPI 모드와 저해상도 중복 모드까지 받아 온다.
    private static let modeOptions = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary

    func activeDisplays() -> [(id: CGDirectDisplayID, name: String, isBuiltin: Bool, isMain: Bool)] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        let names = Self.screenNames()
        var externalIndex = 0
        return ids.prefix(Int(count)).compactMap { id in
            // 미러링 대상(다른 화면을 따라 그리는 쪽)은 따로 바꿀 수 없으므로 뺀다.
            if CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay { return nil }
            let builtin = CGDisplayIsBuiltin(id) != 0
            if !builtin { externalIndex += 1 }
            let name = names[id] ?? (builtin ? "내장 디스플레이" : "디스플레이 \(externalIndex)")
            return (id, name, builtin, CGDisplayIsMain(id) != 0)
        }
    }

    private static func screenNames() -> [CGDirectDisplayID: String] {
        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                names[number.uint32Value] = screen.localizedName
            }
        }
        return names
    }

    private func cgModes(for display: CGDirectDisplayID) -> [CGDisplayMode] {
        (CGDisplayCopyAllDisplayModes(display, Self.modeOptions) as? [CGDisplayMode]) ?? []
    }

    func modes(for display: CGDirectDisplayID) -> [DisplayMode] {
        cgModes(for: display).map(Self.value)
    }

    func currentMode(for display: CGDirectDisplayID) -> DisplayMode? {
        CGDisplayCopyDisplayMode(display).map(Self.value)
    }

    func setMode(_ mode: DisplayMode, for display: CGDirectDisplayID, persistence: DisplayModePersistence) -> Bool {
        let all = cgModes(for: display)
        guard let target = all.first(where: { $0.ioDisplayModeID == mode.modeID })
                ?? all.first(where: { Self.value($0).key == mode.key }) else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, display, target, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        // .forAppOnly 는 앱이 끝나면 되돌아가지만 '유지' 뒤 저장한 모드와 섞일 수 있어 쓰지 않는다.
        return CGCompleteDisplayConfiguration(config, persistence == .permanent ? .permanently : .forSession) == .success
    }

    func observeChanges(_ handler: (() -> Void)?) {
        self.handler = handler
        let info = Unmanaged.passUnretained(self).toOpaque()
        if handler != nil, !registered {
            registered = CGDisplayRegisterReconfigurationCallback(Self.callback, info) == .success
        } else if handler == nil, registered {
            CGDisplayRemoveReconfigurationCallback(Self.callback, info)
            registered = false
        }
    }

    private static let callback: CGDisplayReconfigurationCallBack = { _, flags, info in
        // 바뀌기 시작할 때 한 번, 끝난 뒤 한 번 오므로 끝난 쪽만 본다.
        guard !flags.contains(.beginConfigurationFlag), let info else { return }
        let backend = Unmanaged<CGDisplayBackend>.fromOpaque(info).takeUnretainedValue()
        DispatchQueue.main.async {
            MainActor.assumeIsolated { backend.handler?() }
        }
    }

    static func value(_ mode: CGDisplayMode) -> DisplayMode {
        DisplayMode(modeID: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                    pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight, refreshRate: mode.refreshRate,
                    ioFlags: mode.ioFlags, isUsableForDesktopGUI: mode.isUsableForDesktopGUI())
    }
}
