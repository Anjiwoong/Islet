import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// ⌘Tab 을 가로채는 CGEventTap (AltTab 과 같은 방식: 세션 탭 · 맨 앞 삽입).
///
/// ⌘Tab 키다운을 삼켜 macOS 기본 앱 전환기가 뜨지 않게 하고, 스위처가 열려 있는 동안에는
/// ⌘ 를 누른 채 누르는 Tab/⇧Tab/`/방향키/Esc/↩ 도 삼켜서 스위처 조작으로 쓴다.
/// ⌘Q·⌘W 등 그 밖의 키는 그대로 통과시킨다. 손쉬운 사용 권한이 없으면 탭 생성이 실패한다.
@MainActor
final class CommandTabTap {
    enum Action: Equatable {
        case pass
        /// 이벤트만 삼킨다 (짝이 되는 keyUp 등).
        case swallow
        case begin(reverse: Bool)
        case next, previous, up, down, cancel, commit
    }

    var onAction: ((Action) -> Void)?
    /// 스위처가 열려 있는지 (탭이 조작 키를 가로챌지 판단).
    var isSwitcherActive: () -> Bool = { false }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    /// 탭 생성. 권한이 없으면 false (이때 macOS 기본 ⌘Tab 이 그대로 동작한다).
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<CommandTabTap>.fromOpaque(refcon).takeUnretainedValue()
                return MainActor.assumeIsolated { me.handle(type: type, event: event) }
            },
            userInfo: refcon) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // 콜백이 느리거나 사용자 입력으로 탭이 꺼지면 바로 다시 켠다.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let action = Self.decide(type: type, keyCode: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                                 flags: event.flags, switcherActive: isSwitcherActive())
        switch action {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        default:
            onAction?(action)
            return nil
        }
    }

    /// 이벤트 하나를 어떻게 처리할지 (순수 함수 — 테스트 대상).
    nonisolated static func decide(type: CGEventType, keyCode: Int, flags: CGEventFlags, switcherActive: Bool) -> Action {
        guard type == .keyDown || type == .keyUp else { return .pass }
        let command = flags.contains(.maskCommand)
        // ⌃·⌥ 가 함께 눌린 조합(⌘⌥Tab 등)은 건드리지 않는다.
        guard command, !flags.contains(.maskControl), !flags.contains(.maskAlternate) else { return .pass }
        let shift = flags.contains(.maskShift)

        if type == .keyUp {
            let handled: Set<Int> = [kVK_Tab, kVK_ANSI_Grave, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Escape, kVK_Return]
            if keyCode == kVK_Tab || (switcherActive && handled.contains(keyCode)) { return .swallow }
            return .pass
        }

        if keyCode == kVK_Tab {
            return switcherActive ? (shift ? .previous : .next) : .begin(reverse: shift)
        }
        guard switcherActive else { return .pass }
        switch keyCode {
        case kVK_ANSI_Grave: return shift ? .next : .previous   // ⌘` 는 거꾸로
        case kVK_LeftArrow: return .previous
        case kVK_RightArrow: return .next
        case kVK_UpArrow: return .up
        case kVK_DownArrow: return .down
        case kVK_Escape: return .cancel
        case kVK_Return: return .commit
        default: return .pass // ⌘Q·⌘W 등은 그대로 앱으로
        }
    }
}
