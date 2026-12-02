import SwiftUI
import IsletCore

/// 입력기 자동 전환 — 앱이 앞으로 올 때 앱별로 지정한 기본 입력기(한/영 등)로 자동 전환합니다.
/// 아직 구현되지 않음. AppDelegate.features 에 이미 등록되어 있으므로 이 모듈 안에서만 구현하면 된다.
@MainActor
public final class InputSourceFeature: IsletFeature {
    public let id = "inputSource"
    public let title = "입력기 자동 전환"
    public let systemImage = "keyboard"
    public let isImplemented = false

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(ComingSoonView(title: title, summary: "앱이 앞으로 올 때 앱별로 지정한 기본 입력기(한/영 등)로 자동 전환합니다."))
    }
}
