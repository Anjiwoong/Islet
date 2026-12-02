import SwiftUI
import IsletCore

/// 잠자기 방지 — 지정한 시간 동안 또는 수동으로 해제할 때까지 Mac 이 잠들지 않게 합니다.
/// 아직 구현되지 않음. AppDelegate.features 에 이미 등록되어 있으므로 이 모듈 안에서만 구현하면 된다.
@MainActor
public final class KeepAwakeFeature: IsletFeature {
    public let id = "keepAwake"
    public let title = "잠자기 방지"
    public let systemImage = "cup.and.saucer"
    public let isImplemented = false

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(ComingSoonView(title: title, summary: "지정한 시간 동안 또는 수동으로 해제할 때까지 Mac 이 잠들지 않게 합니다."))
    }
}
