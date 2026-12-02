import SwiftUI
import IsletCore

/// 윈도우 정렬 — 단축키로 창을 화면 절반·사분면·최대화 등으로 정렬합니다.
/// 아직 구현되지 않음. AppDelegate.features 에 이미 등록되어 있으므로 이 모듈 안에서만 구현하면 된다.
@MainActor
public final class WindowFeature: IsletFeature {
    public let id = "window"
    public let title = "윈도우 정렬"
    public let systemImage = "rectangle.split.2x1"
    public let isImplemented = false

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(ComingSoonView(title: title, summary: "단축키로 창을 화면 절반·사분면·최대화 등으로 정렬합니다."))
    }
}
