import Foundation
import Combine

/// Islet 자체 방해금지 모드: 켜 둔 동안 노치가 알림·곡 변경 같은 이유로 저절로 뜨지 않는다.
///
/// 메뉴바 메뉴·펼친 아일랜드의 달 버튼·설정 화면이 같은 상태(`shared`)를 켜고 끈다.
/// UserDefaults 에 저장하므로 앱을 다시 시작해도 유지된다.
@MainActor
public final class QuietMode: ObservableObject {
    public static let shared = QuietMode()
    public static let defaultsKey = "quietMode.enabled"

    @Published public var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            defaults.set(isOn, forKey: Self.defaultsKey)
            IsletFeatureStatus.post()
        }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isOn = defaults.bool(forKey: Self.defaultsKey)
    }

    public func toggle() { isOn.toggle() }
}

/// 방해금지 중 어떤 이벤트를 노치에 띄워도 되는지 (순수 — 테스트 대상).
///
/// 사용자가 방금 직접 한 동작의 결과(볼륨·밝기 키, 색상 추출, 복사 확인, 키보드 청소, 스크린샷 등)는 그대로 보이고,
/// 사용자가 하지 않았는데 생기는 일(다른 앱 알림, 곡 변경, 충전·배터리, 기기 연결, 받은 파일, 마이크·카메라 사용,
/// 앱 전환에 따른 입력기 자동 전환)은 막는다. 막힌 알림도 목록에는 그대로 쌓인다.
public enum QuietModePolicy {
    /// 사용자가 하지 않았는데 저절로 생기는 이벤트 종류.
    public static let automaticKinds: Set<IsletEvent.Kind> = [
        .appNotification, .music, .power, .bluetooth, .download, .microphone, .inputSource,
    ]

    public static func allowsShow(_ kind: IsletEvent.Kind, quiet: Bool) -> Bool {
        !(quiet && automaticKinds.contains(kind))
    }

    /// 방해금지 중에는 접힌 노치도 재생 중·안 읽은 알림·보관 개수로 넓어지지 않는다.
    public static func allowsCollapsedActivity(quiet: Bool) -> Bool { !quiet }
}
