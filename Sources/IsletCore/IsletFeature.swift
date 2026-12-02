import SwiftUI

/// Islet 의 모든 기능 모듈이 따르는 공통 인터페이스.
/// 앱(Islet 타깃)은 이 프로토콜만 알고, 각 기능의 구현은 자기 모듈 안에 숨긴다.
@MainActor
public protocol IsletFeature: AnyObject {
    /// 저장 키 등에 쓰는 고정 식별자 (예: "launcher").
    var id: String { get }
    /// 설정 창 사이드바에 표시할 이름.
    var title: String { get }
    /// SF Symbols 이름.
    var systemImage: String { get }
    /// 아직 구현되지 않은 기능은 false — 설정 창에 "준비 중"으로 표시된다.
    var isImplemented: Bool { get }

    /// 앱 시작 시 호출. 단축키 등록·옵저버 설치 등.
    func start()
    /// 앱 종료 시 호출.
    func stop()
    /// 설정 창 오른쪽 영역에 표시할 뷰.
    func makeSettingsView() -> AnyView
}

public extension IsletFeature {
    var isImplemented: Bool { true }
    func start() {}
    func stop() {}
}

/// 아직 구현되지 않은 기능을 위한 기본 설정 화면.
public struct ComingSoonView: View {
    let title: String
    let summary: String

    public init(title: String, summary: String) {
        self.title = title
        self.summary = summary
    }

    public var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "hammer")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(title).font(.title2.bold())
            Text(summary)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("준비 중인 기능입니다.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
