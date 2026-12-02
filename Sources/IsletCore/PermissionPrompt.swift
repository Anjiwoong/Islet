import Foundation

/// 권한 요청 대화상자를 한 번만 띄우기 위한 조절기 (순수 로직 — 테스트 대상).
///
/// 단축키를 누를 때마다 시스템 권한 창이 반복해서 뜨지 않도록, 앱 실행 동안 권한별로 처음 한 번만
/// `request` 를 호출하고 그 뒤로는 false 를 돌려준다 (호출한 쪽은 비프음·설정 탭 배너로 안내).
@MainActor
public final class PermissionPromptThrottle {
    public static let shared = PermissionPromptThrottle()

    private var prompted: Set<Permission> = []
    private let isGranted: (Permission) -> Bool
    private let request: (Permission) -> Void

    public init(isGranted: ((Permission) -> Bool)? = nil, request: ((Permission) -> Void)? = nil) {
        self.isGranted = isGranted ?? { permission in MainActor.assumeIsolated { permission.isGranted } }
        self.request = request ?? { permission in MainActor.assumeIsolated { _ = permission.request() } }
    }

    /// 권한이 있으면 true. 없으면 처음 한 번만 시스템 안내를 띄우고 false.
    /// 권한 여부는 매번 실시간으로 확인하므로 허용하면 재시작 없이 바로 true 가 된다.
    @discardableResult
    public func ensure(_ permission: Permission) -> Bool {
        if isGranted(permission) { return true }
        if prompted.insert(permission).inserted { request(permission) }
        return false
    }
}
