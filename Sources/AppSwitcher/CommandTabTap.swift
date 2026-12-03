import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// ⌘Tab 을 가로채는 CGEventTap (세션 탭 · 맨 앞 삽입).
///
/// ⌘Tab 키다운을 삼켜 macOS 기본 앱 전환기가 뜨지 않게 하고, 스위처가 열려 있는 동안에는
/// ⌘ 를 누른 채 누르는 Tab/⇧Tab/`/방향키/Esc/↩ 와 W(창 닫기)·M(최소화)·Q(앱 종료)·H(숨기기)도 삼켜서
/// 스위처 조작으로 쓴다. 스위처가 닫혀 있을 때 ⌘Q·⌘W 등 그 밖의 키는 그대로 통과시킨다.
/// '같은 앱 창 전환'을 켜면 ⌘` 로 맨 앞 앱의 창만 담은 스위처를 연다. 손쉬운 사용 권한이 없으면 탭 생성이 실패한다.
///
/// 탭은 전용 스레드의 런루프에서 돈다. 모든 키 입력이 이 콜백을 거쳐 다음 앱으로 가므로, 메인 스레드가
/// 다른 일(다른 앱 접근성 조회 등)로 잠깐 멈춰도 맥 전체 키 입력이 늦어지지 않게 하기 위해서다.
/// 콜백은 순수 판단(`decide`)과 잠금으로 보호한 상태만 읽고, 스위처 조작은 메인 큐로 넘긴다.
final class CommandTabTap: @unchecked Sendable {
    enum Action: Equatable {
        case pass
        /// 이벤트만 삼킨다 (짝이 되는 keyUp 등).
        case swallow
        case begin(reverse: Bool)
        /// ⌘` : 맨 앞 앱의 창끼리만 전환.
        case beginSameApp(reverse: Bool)
        case next, previous, up, down, cancel, commit
        /// 고른 항목에 적용: W 창 닫기 · M 최소화(다시 누르면 되돌리기) · Q 앱 종료 · H 앱 숨기기(다시 누르면 보이기).
        case closeWindow, minimizeWindow, quitApp, hideApp
    }

    /// 스위처 조작 (메인 스레드에서 불린다).
    var onAction: (@MainActor (Action) -> Void)?

    private let lock = NSLock()
    /// 스위처가 열려 있는지 (메인에서 설정, 탭 스레드에서 읽음).
    private var switcherOpen = false
    /// ⌘Tab 을 눌러 스위처를 여는 중 (탭 스레드에서 켜고, 메인에서 처리하면 끈다).
    private var beginPending = false
    /// ⌘` 로 같은 앱 창 스위처를 열지 (설정, 메인에서 설정).
    private var sameAppShortcut = false
    /// 지금 스위처를 ⌘` 로 열었는지 (그때는 ` 가 '다음').
    private var sameAppMode = false
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    var isRunning: Bool { lock.withLock { tap != nil } }

    /// 스위처가 열리고 닫힐 때 메인에서 알려 준다.
    func setSwitcherOpen(_ open: Bool) {
        lock.withLock {
            switcherOpen = open
            if !open { sameAppMode = false }
        }
    }

    /// ⌘` 같은 앱 창 전환을 쓸지 (설정이 바뀌면 메인에서 알려 준다).
    func setSameAppShortcut(_ enabled: Bool) { lock.withLock { sameAppShortcut = enabled } }

    /// ⌘Tab 처리를 메인에서 시작했으면 '여는 중' 표시를 끈다.
    func beginHandled() { lock.withLock { beginPending = false } }

    /// 탭 생성. 권한이 없으면 false (이때 macOS 기본 ⌘Tab 이 그대로 동작한다).
    func start() -> Bool {
        guard !isRunning else { return true }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else { ready.signal(); return }
            self.runTapLoop(ready: ready)
        }
        thread.name = "Islet.CommandTabTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return isRunning
    }

    func stop() {
        let (tap, runLoop): (CFMachPort?, CFRunLoop?) = lock.withLock {
            defer { self.tap = nil; self.runLoop = nil; beginPending = false }
            return (self.tap, self.runLoop)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    /// 탭 스레드 본체: 탭을 만들어 이 스레드 런루프에 붙이고, `stop()` 까지 돈다.
    private func runTapLoop(ready: DispatchSemaphore) {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<CommandTabTap>.fromOpaque(refcon).takeUnretainedValue()
                return me.handle(type: type, event: event)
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
        // stop() 이 탭을 무효화하고(소스가 빠짐) 런루프를 멈추면 돌아온다. 그동안 self 는 이 스레드가 붙잡고 있다
        // (콜백이 unretained 포인터를 쓰므로).
        CFRunLoopRun()
        CFRunLoopRemoveSource(loop, source, .commonModes)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // 콜백이 느리거나 사용자 입력으로 탭이 꺼지면 바로 다시 켠다.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = lock.withLock({ self.tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let action: Action = lock.withLock {
            let action = Self.decide(type: type, keyCode: keyCode, flags: event.flags, switcherActive: switcherOpen || beginPending,
                                     sameAppShortcut: sameAppShortcut, sameAppMode: sameAppMode)
            // 메인이 스위처를 열기 전에 이어 들어온 Tab 도 '다음'으로 처리되도록 바로 표시한다.
            switch action {
            case .begin: beginPending = true; sameAppMode = false
            case .beginSameApp: beginPending = true; sameAppMode = true
            default: break
            }
            return action
        }
        switch action {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        default:
            // 순서는 메인 큐 FIFO 로 유지된다.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onAction?(action) }
            }
            return nil
        }
    }

    /// 이벤트 하나를 어떻게 처리할지 (순수 함수 — 테스트 대상).
    /// - Parameters:
    ///   - sameAppShortcut: ⌘` 로 같은 앱 창 스위처를 여는 설정.
    ///   - sameAppMode: 지금 스위처를 ⌘` 로 열었는지 (그때는 ` 가 '다음', ⇧` 가 '이전').
    static func decide(type: CGEventType, keyCode: Int, flags: CGEventFlags, switcherActive: Bool,
                       sameAppShortcut: Bool = false, sameAppMode: Bool = false) -> Action {
        guard type == .keyDown || type == .keyUp else { return .pass }
        let command = flags.contains(.maskCommand)
        // ⌃·⌥ 가 함께 눌린 조합(⌘⌥Tab 등)은 건드리지 않는다.
        guard command, !flags.contains(.maskControl), !flags.contains(.maskAlternate) else { return .pass }
        let shift = flags.contains(.maskShift)

        if type == .keyUp {
            if keyCode == kVK_Tab || (switcherActive && handledKeys.contains(keyCode)) { return .swallow }
            if keyCode == kVK_ANSI_Grave && sameAppShortcut { return .swallow }
            return .pass
        }

        if keyCode == kVK_Tab {
            return switcherActive ? (shift ? .previous : .next) : .begin(reverse: shift)
        }
        if keyCode == kVK_ANSI_Grave && !switcherActive {
            return sameAppShortcut ? .beginSameApp(reverse: shift) : .pass
        }
        guard switcherActive else { return .pass }
        switch keyCode {
        case kVK_ANSI_Grave:
            // ⌘Tab 으로 열었으면 ⌘` 는 거꾸로, ⌘` 로 열었으면 ` 가 앞으로.
            return sameAppMode ? (shift ? .previous : .next) : (shift ? .next : .previous)
        case kVK_LeftArrow: return .previous
        case kVK_RightArrow: return .next
        case kVK_UpArrow: return .up
        case kVK_DownArrow: return .down
        case kVK_Escape: return .cancel
        case kVK_Return: return .commit
        case kVK_ANSI_W where !shift: return .closeWindow
        case kVK_ANSI_M where !shift: return .minimizeWindow
        case kVK_ANSI_Q where !shift: return .quitApp
        case kVK_ANSI_H where !shift: return .hideApp
        default: return .pass // 그 밖의 ⌘ 조합은 그대로 앱으로
        }
    }

    /// 스위처가 열려 있는 동안 keyUp 도 삼키는 키 (keyDown 을 삼킨 짝).
    private static let handledKeys: Set<Int> = [kVK_Tab, kVK_ANSI_Grave, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
                                                kVK_Escape, kVK_Return, kVK_ANSI_W, kVK_ANSI_M, kVK_ANSI_Q, kVK_ANSI_H]
}
