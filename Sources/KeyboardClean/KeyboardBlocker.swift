import CoreGraphics
import Foundation

/// CGEventTap 으로 모든 키보드 입력을 막는다. 마우스·트랙패드는 그대로 통과한다.
///
/// 막는 이벤트: keyDown / keyUp / flagsChanged(수정키·Fn·Caps Lock) /
/// NX_SYSDEFINED(14: 볼륨·밝기·재생 같은 미디어 키, 키보드 백라이트 키 등).
/// 손쉬운 사용 권한이 없으면 탭 생성이 실패한다.
@MainActor
final class KeyboardBlocker {
    enum StartError: Error, Equatable {
        case permissionDenied
        case tapCreationFailed

        var message: String {
            switch self {
            case .permissionDenied:
                "손쉬운 사용 권한이 없어 키보드 입력을 막을 수 없습니다. 시스템 설정 › 개인정보 보호 및 보안 › 손쉬운 사용에서 Islet 을 켜 주세요."
            case .tapCreationFailed:
                "키보드 이벤트 탭을 만들지 못했습니다. 손쉬운 사용·입력 모니터링 권한을 확인한 뒤 Islet 을 다시 실행해 주세요."
            }
        }
    }

    /// NX_SYSDEFINED — 미디어·밝기 키는 이 타입으로 온다.
    nonisolated static let systemDefinedEventType: UInt32 = 14

    nonisolated static var eventMask: CGEventMask {
        let types: [UInt32] = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue,
                               CGEventType.flagsChanged.rawValue, systemDefinedEventType]
        return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1)) }
    }

    /// 마우스 계열 이벤트는 마스크에 없으므로 통과한다.
    nonisolated static func shouldBlock(_ type: CGEventType) -> Bool {
        eventMask & (CGEventMask(1) << CGEventMask(type.rawValue)) != 0
    }

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var blockedCount = 0

    var isActive: Bool { tap != nil }

    func start(accessibilityGranted: Bool) throws(StartError) {
        guard tap == nil else { return }
        guard accessibilityGranted else { throw .permissionDenied }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let blocker = Unmanaged<KeyboardBlocker>.fromOpaque(refcon).takeUnretainedValue()
                // 시스템이 탭을 꺼 버리면(시간 초과 등) 즉시 다시 켠다.
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    MainActor.assumeIsolated { blocker.reenable() }
                    return Unmanaged.passUnretained(event)
                }
                if KeyboardBlocker.shouldBlock(type) {
                    MainActor.assumeIsolated { blocker.blockedCount += 1 }
                    return nil // 이벤트를 삼킨다
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            throw .tapCreationFailed
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        runLoopSource = source
        blockedCount = 0
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        runLoopSource = nil
    }

    private func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}
