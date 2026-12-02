import Foundation

/// 자동 업데이트 상태와 동작. 설정 '일반'·메뉴바 패널이 이 모델만 보고, 실제 업데이트 엔진(Sparkle)은 앱이 연결한다.
@MainActor
public final class UpdateControls: ObservableObject {
    /// 업데이트 엔진이 연결돼 있는지 (/Applications 밖 개발 빌드나 `swift run` 이면 false).
    @Published public var isAvailable = false
    /// 하루 한 번 자동으로 새 버전을 확인할지.
    @Published public var automaticallyChecks = true
    /// 지금 확인할 수 있는지 (이미 확인·설치 중이면 false).
    @Published public var canCheck = true
    @Published public var lastCheckDate: Date?

    public var onSetAutomaticallyChecks: (Bool) -> Void = { _ in }
    public var onCheckNow: () -> Void = {}

    public init() {}

    public func setAutomaticallyChecks(_ value: Bool) {
        automaticallyChecks = value
        onSetAutomaticallyChecks(value)
    }

    public func checkNow() {
        guard isAvailable, canCheck else { return }
        onCheckNow()
    }
}
