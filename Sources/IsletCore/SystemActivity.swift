import AppKit

/// 잠자기·화면 꺼짐·화면 잠금·사용자 전환 상태 (순수 값 — 테스트 대상).
public struct SystemActivityState: Equatable, Sendable {
    public var systemAsleep = false
    public var screensAsleep = false
    public var screenLocked = false
    public var sessionInactive = false

    public init() {}

    /// 사용자가 화면을 보고 있을 수 있는 상태. 아니면 주기적으로 도는 확인을 멈춘다.
    public var isActive: Bool { !systemAsleep && !screensAsleep && !screenLocked && !sessionInactive }

    public enum Change: Sendable {
        case willSleep, didWake, screensDidSleep, screensDidWake, locked, unlocked, sessionResigned, sessionBecameActive
    }

    public mutating func apply(_ change: Change) {
        switch change {
        case .willSleep: systemAsleep = true
        case .didWake:
            // 깨어나면 화면도 켜진 것으로 본다 (잠금 여부는 잠금 알림이 따로 알려 준다).
            systemAsleep = false
            screensAsleep = false
        case .screensDidSleep: screensAsleep = true
        case .screensDidWake: screensAsleep = false
        case .locked: screenLocked = true
        case .unlocked: screenLocked = false
        case .sessionResigned: sessionInactive = true
        case .sessionBecameActive: sessionInactive = false
        }
    }
}

/// 잠자기·화면 꺼짐·화면 잠금 동안 타이머를 멈추고, 돌아오면 다시 켜도록 알려 준다.
///
/// `didChange` 알림(메인)을 받아 `isActive` 를 보고 타이머를 멈추거나 다시 켠다.
@MainActor
public final class SystemActivity {
    public static let shared = SystemActivity()
    public static let didChange = Notification.Name("IsletSystemActivityDidChange")

    public private(set) var state = SystemActivityState()
    public var isActive: Bool { state.isActive }
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    private init() {
        let ws = NSWorkspace.shared.notificationCenter
        let workspace: [(Notification.Name, SystemActivityState.Change)] = [
            (NSWorkspace.willSleepNotification, .willSleep),
            (NSWorkspace.didWakeNotification, .didWake),
            (NSWorkspace.screensDidSleepNotification, .screensDidSleep),
            (NSWorkspace.screensDidWakeNotification, .screensDidWake),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionResigned),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionBecameActive),
        ]
        for (name, change) in workspace {
            observers.append((ws, ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply(change) }
            }))
        }
        let distributed = DistributedNotificationCenter.default()
        let lock: [(String, SystemActivityState.Change)] = [("com.apple.screenIsLocked", .locked), ("com.apple.screenIsUnlocked", .unlocked)]
        for (name, change) in lock {
            observers.append((distributed, distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply(change) }
            }))
        }
    }

    private func apply(_ change: SystemActivityState.Change) {
        let wasActive = state.isActive
        state.apply(change)
        guard state.isActive != wasActive else { return }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// 상태가 바뀔 때마다 부른다 (메인). 반환값을 removeObserver 로 해제.
    public func observe(_ handler: @escaping @MainActor (Bool) -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: Self.didChange, object: self, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self.isActive)
            }
        }
    }
}
