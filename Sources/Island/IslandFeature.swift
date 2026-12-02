import SwiftUI
import IsletCore

/// 다이내믹 아일랜드 — 화면 상단 중앙(노치 없는 외장 모니터 포함)에 알림·음악 컨트롤을 띄웁니다.
/// 아직 구현되지 않음. AppDelegate.features 에 이미 등록되어 있으므로 이 모듈 안에서만 구현하면 된다.
@MainActor
public final class IslandFeature: IsletFeature {
    public let id = "island"
    public let title = "다이내믹 아일랜드"
    public let systemImage = "capsule"
    public let isImplemented = false

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(ComingSoonView(title: title, summary: "화면 상단 중앙(노치 없는 외장 모니터 포함)에 알림·음악 컨트롤을 띄웁니다."))
    }
}
