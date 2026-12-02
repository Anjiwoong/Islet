import SwiftUI
import IsletCore

/// 앱 삭제 — 앱과 관련 지원 파일(캐시·환경설정 등)을 함께 찾아 삭제합니다.
/// 아직 구현되지 않음. AppDelegate.features 에 이미 등록되어 있으므로 이 모듈 안에서만 구현하면 된다.
@MainActor
public final class UninstallerFeature: IsletFeature {
    public let id = "uninstaller"
    public let title = "앱 삭제"
    public let systemImage = "trash"
    public let isImplemented = false

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(ComingSoonView(title: title, summary: "앱과 관련 지원 파일(캐시·환경설정 등)을 함께 찾아 삭제합니다."))
    }
}
