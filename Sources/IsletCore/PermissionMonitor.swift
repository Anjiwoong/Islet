import Combine
import Foundation

/// 권한 상태를 주기적으로 다시 읽어 SwiftUI 에 알린다 (권한은 시스템 설정에서 바뀌어도 알림이 오지 않음).
@MainActor
public final class PermissionMonitor: ObservableObject {
    public static let shared = PermissionMonitor()

    @Published public private(set) var granted: [Permission: Bool] = [:]
    private var timer: Timer?
    private var users = 0
    private let check: (Permission) -> Bool

    public init(check: ((Permission) -> Bool)? = nil) {
        self.check = check ?? { permission in MainActor.assumeIsolated { permission.isGranted } }
        refresh()
    }

    public func isGranted(_ permission: Permission) -> Bool { granted[permission] ?? false }

    /// 빠진 권한 (입력 순서 유지, 중복 제거).
    public func missing(_ permissions: [Permission]) -> [Permission] {
        var seen = Set<Permission>()
        return permissions.filter { !isGranted($0) && seen.insert($0).inserted }
    }

    public func refresh() {
        var next: [Permission: Bool] = [:]
        for permission in Permission.allCases { next[permission] = check(permission) }
        if next != granted { granted = next }
    }

    /// 화면(설정 창·메뉴바 패널)이 보이는 동안만 폴링한다. begin/end 는 짝을 맞춘다.
    public func beginObserving() {
        users += 1
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    public func endObserving() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
    }
}
