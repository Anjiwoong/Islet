import SwiftUI
import IsletCore

/// 앱 스위처 — 창 미리보기가 있는 Alt-Tab 방식 앱/창 전환기입니다.
/// 아직 구현되지 않음. AppDelegate.features 에 이미 등록되어 있으므로 이 모듈 안에서만 구현하면 된다.
@MainActor
public final class AppSwitcherFeature: IsletFeature {
    public let id = "appSwitcher"
    public let title = "앱 스위처"
    public let systemImage = "square.stack.3d.up"
    public let isImplemented = false

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(ComingSoonView(title: title, summary: "창 미리보기가 있는 Alt-Tab 방식 앱/창 전환기입니다."))
    }
}
