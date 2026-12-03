import AppKit
import IsletCore

/// Space 전환(트랙패드 좌우 스와이프·Space 이동 단축키) 시작과 끝 판단 (순수 로직 — 테스트 대상).
///
/// 창을 지금 Space 에만 두면(`IslandSpaces`) 넘기는 동안 이전 Space 쪽에 아일랜드가 함께 밀려 나가며 보인다.
/// 전환이 시작되는 순간 숨기고, Space 가 바뀌었다는 알림(또는 제스처 취소·시간 초과)으로 다시 보이게 한다.
enum SpaceSwitch {
    enum GesturePhase: Equatable { case began, changed, ended, cancelled }

    enum Signal: Equatable {
        /// 트랙패드 Space 스와이프 (horizontal: 좌우로 넘기는 제스처인지).
        case gesture(GesturePhase, horizontal: Bool)
        /// Space 이동 단축키 (⌃←/⌃→, ⌃숫자, Mission Control).
        case shortcut
        /// `activeSpaceDidChange`
        case spaceChanged
    }

    // MARK: 제스처 이벤트 판별

    /// kCGSEventGesture · kCGSEventDockControl (Space 스와이프는 DockControl 로 온다).
    static let gestureEventType: UInt32 = 29
    static let dockControlEventType: UInt32 = 30
    /// CGEvent 필드: 제스처 HID 종류 · 스와이프 방향 · 단계.
    static let hidTypeField: UInt32 = 110
    static let swipeMotionField: UInt32 = 123
    static let phaseField: UInt32 = 132
    /// kIOHIDEventTypeDockSwipe
    static let dockSwipeHIDType: Int64 = 23
    /// kCGSGestureMotionHorizontal
    static let horizontalMotion: Int64 = 1

    /// 탭으로 받은 제스처 이벤트를 신호로. Space 스와이프가 아니면 nil.
    static func gestureSignal(eventType: UInt32, hidType: Int64, motion: Int64, phase: Int64) -> Signal? {
        guard eventType == gestureEventType || eventType == dockControlEventType, hidType == dockSwipeHIDType else { return nil }
        let p: GesturePhase
        switch phase {
        case 1: p = .began
        case 2: p = .changed
        case 4: p = .ended
        case 8: p = .cancelled
        default: return nil
        }
        return .gesture(p, horizontal: motion == horizontalMotion)
    }

    // MARK: 단축키

    struct Shortcut: Hashable {
        var keyCode: Int64
        /// ⇧⌃⌥⌘ 만 (fn·숫자 키패드 표시는 뺀다).
        var modifiers: UInt64

        static let relevantModifiers: UInt64 = 0x20000 | 0x40000 | 0x80000 | 0x100000

        init(keyCode: Int64, modifiers: UInt64) {
            self.keyCode = keyCode
            self.modifiers = modifiers & Self.relevantModifiers
        }
    }

    /// 시스템 단축키 ID: 32·34 Mission Control, 79·80 왼쪽 Space, 81·82 오른쪽 Space, 118~126 데스크톱 1~9.
    static let symbolicHotKeyIDs = [32, 34, 79, 80, 81, 82] + Array(118...126)
    /// macOS 기본 키 (설정 항목에 키 값이 없으면 이것을 쓴다).
    static let defaultShortcuts: [Int: Shortcut] = [
        32: Shortcut(keyCode: 126, modifiers: 0x40000),
        34: Shortcut(keyCode: 126, modifiers: 0x40000 | 0x20000),
        79: Shortcut(keyCode: 123, modifiers: 0x40000),
        80: Shortcut(keyCode: 123, modifiers: 0x40000 | 0x20000),
        81: Shortcut(keyCode: 124, modifiers: 0x40000),
        82: Shortcut(keyCode: 124, modifiers: 0x40000 | 0x20000),
    ]
    /// 설정에 항목이 아예 없을 때 켜져 있는 것: ⌃↑ Mission Control, ⌃← ⌃→.
    static let enabledByDefault: Set<Int> = [32, 79, 81]
    /// Mission Control 키 (Apple 키보드 F3).
    static let missionControlKey = Shortcut(keyCode: 160, modifiers: 0)

    /// `com.apple.symbolichotkeys` 의 `AppleSymbolicHotKeys` 에서 켜진 Space 이동 단축키.
    static func shortcuts(fromSymbolicHotKeys hotkeys: [String: Any]?) -> Set<Shortcut> {
        var result: Set<Shortcut> = [missionControlKey]
        for id in symbolicHotKeyIDs {
            guard let entry = hotkeys?[String(id)] as? [String: Any] else {
                if enabledByDefault.contains(id), let fallback = defaultShortcuts[id] { result.insert(fallback) }
                continue
            }
            guard (entry["enabled"] as? NSNumber)?.boolValue ?? true else { continue }
            // 켜기만 하고 키를 바꾼 적이 없으면 키 값이 없다.
            guard let value = entry["value"] as? [String: Any],
                  let parameters = value["parameters"] as? [NSNumber], parameters.count >= 3 else {
                if let fallback = defaultShortcuts[id] { result.insert(fallback) }
                continue
            }
            let keyCode = parameters[1].int64Value
            guard keyCode >= 0, keyCode != 65535 else { continue }
            result.insert(Shortcut(keyCode: keyCode, modifiers: parameters[2].uint64Value))
        }
        return result
    }

    static func readSystemShortcuts() -> Set<Shortcut> {
        shortcuts(fromSymbolicHotKeys: UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"))
    }

    // MARK: 숨김·표시 상태

    struct Tracker: Equatable {
        enum Mode: Equatable {
            case idle
            /// 손가락으로 넘기는 중.
            case swiping
            /// 손을 뗐고 Space 가 바뀌길 기다리는 중.
            case settling
            /// 단축키로 넘기는 중.
            case shortcut
        }

        /// 넘기는 중 마지막 제스처 이벤트 뒤 이만큼 아무 신호가 없으면 다시 보인다.
        static let swipeTimeout: TimeInterval = 1.5
        /// 손을 뗀 뒤 Space 가 바뀌지 않으면 (끝 Space 에서 튕김 등) 다시 보인다.
        static let settleTimeout: TimeInterval = 0.7
        /// 단축키 뒤 Space 가 바뀌지 않으면 (끝 Space·꺼진 단축키) 다시 보인다.
        static let shortcutTimeout: TimeInterval = 1.2

        private(set) var mode: Mode = .idle
        /// 이 시각(시스템 가동 시간 기준)까지 끝 신호가 없으면 다시 보인다.
        private(set) var deadline: TimeInterval?
        /// 넘기는 중에 이미 Space 가 바뀌었는지 (손을 떼면 바로 보인다).
        private var changedDuringSwipe = false

        var isHidden: Bool { mode != .idle }

        mutating func handle(_ signal: Signal, now: TimeInterval) {
            switch signal {
            case .gesture(let phase, let horizontal):
                switch phase {
                case .began, .changed:
                    if mode == .swiping {
                        deadline = now + Self.swipeTimeout
                    } else if horizontal {
                        // 시작 단계를 놓쳐도 첫 이벤트에서 숨긴다.
                        enter(.swiping, deadline: now + Self.swipeTimeout)
                    }
                case .ended:
                    guard mode == .swiping else { return }
                    if changedDuringSwipe { reset() } else { enter(.settling, deadline: now + Self.settleTimeout) }
                case .cancelled:
                    if mode == .swiping || mode == .settling { reset() }
                }
            case .shortcut:
                switch mode {
                case .idle, .shortcut: enter(.shortcut, deadline: now + Self.shortcutTimeout)
                case .swiping, .settling: break
                }
            case .spaceChanged:
                switch mode {
                case .idle: break
                case .swiping: changedDuringSwipe = true
                case .settling, .shortcut: reset()
                }
            }
        }

        /// 끝 신호 없이 시간이 지났는지 확인. 다시 보여야 하면 true.
        mutating func expire(now: TimeInterval) -> Bool {
            guard let deadline, now >= deadline - 0.001 else { return false }
            reset()
            return true
        }

        private mutating func enter(_ mode: Mode, deadline: TimeInterval) {
            if self.mode == .idle { changedDuringSwipe = false }
            self.mode = mode
            self.deadline = deadline
        }

        private mutating func reset() {
            mode = .idle
            deadline = nil
            changedDuringSwipe = false
        }
    }
}

/// Space 전환 시작을 보는 listen-only 탭. 전용 스레드의 런루프에서 돈다 (⌘Tab·볼륨 키 탭과 같은 방식).
/// 콜백은 필드 몇 개를 읽어 판단만 하고, 신호는 메인 큐로 넘긴다. 이벤트를 바꾸거나 막지 않는다.
final class SpaceSwitchTap: @unchecked Sendable {
    /// 전환 신호 (메인 스레드에서 불린다).
    var onSignal: (@MainActor (SpaceSwitch.Signal) -> Void)?

    private let lock = NSLock()
    private var shortcuts: Set<SpaceSwitch.Shortcut> = []
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    /// 탭 스레드에서만 쓴다: 넘기는 중 '진행' 신호는 0.25초에 한 번만 메인으로.
    private var lastChangedSent: TimeInterval = 0
    private static let changedInterval: TimeInterval = 0.25

    var isRunning: Bool { lock.withLock { tap != nil } }

    func setShortcuts(_ value: Set<SpaceSwitch.Shortcut>) { lock.withLock { shortcuts = value } }

    /// 탭 생성. 권한이 없으면 false (창이 이전 Space 와 함께 밀려 나가는 기존 동작).
    func start() -> Bool {
        guard !isRunning else { return true }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else { ready.signal(); return }
            self.runTapLoop(ready: ready)
        }
        thread.name = "Islet.SpaceSwitchTap"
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

    private func runTapLoop(ready: DispatchSemaphore) {
        let mask = (CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue))
            | (CGEventMask(1) << CGEventMask(SpaceSwitch.gestureEventType))
            | (CGEventMask(1) << CGEventMask(SpaceSwitch.dockControlEventType))
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                if let refcon { Unmanaged<SpaceSwitchTap>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event) }
                return Unmanaged.passUnretained(event)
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

    private func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = lock.withLock({ self.tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let signal: SpaceSwitch.Signal
        if type == .keyDown {
            let shortcut = SpaceSwitch.Shortcut(keyCode: event.getIntegerValueField(.keyboardEventKeycode), modifiers: event.flags.rawValue)
            guard lock.withLock({ shortcuts.contains(shortcut) }) else { return }
            signal = .shortcut
        } else {
            guard let field = CGEventField(rawValue: SpaceSwitch.hidTypeField),
                  event.getIntegerValueField(field) == SpaceSwitch.dockSwipeHIDType,
                  let motion = CGEventField(rawValue: SpaceSwitch.swipeMotionField),
                  let phase = CGEventField(rawValue: SpaceSwitch.phaseField),
                  let s = SpaceSwitch.gestureSignal(eventType: type.rawValue, hidType: SpaceSwitch.dockSwipeHIDType,
                                                    motion: event.getIntegerValueField(motion), phase: event.getIntegerValueField(phase)) else { return }
            if case .gesture(.changed, _) = s {
                let now = ProcessInfo.processInfo.systemUptime
                guard now - lastChangedSent >= Self.changedInterval else { return }
                lastChangedSent = now
            }
            signal = s
        }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onSignal?(signal) }
        }
    }
}
