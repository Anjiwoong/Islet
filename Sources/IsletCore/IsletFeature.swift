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
    /// 메뉴바 메뉴에 넣을 항목. 메뉴를 열 때마다 새로 만든다.
    func makeMenuItems() -> [NSMenuItem]
    /// 메뉴바 아이콘을 바꿔 상태를 알리고 싶을 때의 SF Symbol 이름 (nil = 기본 아이콘).
    /// 값이 바뀌면 `IsletFeatureStatus.post()` 를 호출한다.
    var statusSymbol: String? { get }
    /// 이 기능이 동작하려면 꼭 필요한 시스템 권한. 설정 창 사이드바의 주황 점·상단 배너·권한 칩에 쓴다.
    var requiredPermissions: [Permission] { get }
    /// 설정 창 사이드바에 보일지 (다른 페이지에 합쳐진 기능은 false).
    var showsInSettings: Bool { get }
}

/// 기능 상태(메뉴바 아이콘) 변경 알림.
public enum IsletFeatureStatus {
    public static let didChange = Notification.Name("IsletFeatureStatusDidChange")
    @MainActor public static func post() {
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

public extension IsletFeature {
    var isImplemented: Bool { true }
    func start() {}
    func stop() {}
    func makeMenuItems() -> [NSMenuItem] { [] }
    var statusSymbol: String? { nil }
    var requiredPermissions: [Permission] { [] }
    var showsInSettings: Bool { true }
}

/// 설정 창의 특정 페이지를 열라는 요청 (메뉴바 패널·아일랜드·다른 설정 페이지에서 보냄).
public enum IsletSettingsNavigation {
    public static let openPage = Notification.Name("IsletSettingsOpenPage")
    /// 페이지 ID 를 담는 userInfo 키.
    public static let pageKey = "page"
    /// 앱 페이지에서 미리 고를 앱 경로를 담는 userInfo 키.
    public static let appPathKey = "appPath"

    /// `page` 가 nil 이면 마지막으로 보던 페이지로 연다.
    @MainActor public static func open(page: String? = nil, appPath: String? = nil) {
        var info: [String: Any] = [:]
        if let page { info[pageKey] = page }
        if let appPath { info[appPathKey] = appPath }
        NotificationCenter.default.post(name: openPage, object: nil, userInfo: info)
    }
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
