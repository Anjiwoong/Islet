import AppKit
import IsletCore

/// 다른 기능(검색창)이 쓰는 열린 창 목록. 앱 스위처와 같은 방법으로 모은다.
public struct OpenWindow: Sendable {
    public let id: String
    public let title: String
    public let appName: String
    public let appPath: String?
    fileprivate let box: ItemBox
}

/// 스위처 항목을 그대로 들고 있다가 전환할 때 쓴다 (AX 요소는 메인 스레드에서만 만진다).
final class ItemBox: @unchecked Sendable {
    let item: SwitcherItem
    init(_ item: SwitcherItem) { self.item = item }
}

public enum OpenWindows {
    /// 지금 열린 창 (최소화·다른 Space 포함, 창 없는 앱 제외). 다른 앱에 접근성 호출을 하므로 메인 스레드 밖에서 읽는다.
    /// 손쉬운 사용 권한이 없으면 빈 목록.
    public static func load() async -> [OpenWindow] {
        let trusted = await MainActor.run { Permission.accessibility.isGranted }
        guard trusted else { return [] }
        return await Task.detached(priority: .userInitiated) {
            WindowEnumerator.items(trusted: true).compactMap { item -> OpenWindow? in
                guard item.candidate.kind != .appOnly, !item.title.isEmpty else { return nil }
                return OpenWindow(id: item.id, title: item.title, appName: item.appName,
                                  appPath: item.app.bundleURL?.path, box: ItemBox(item))
            }
        }.value
    }

    /// 그 창으로 이동한다 (다른 Space 면 그 Space 로).
    @MainActor
    public static func activate(_ window: OpenWindow) {
        WindowActivator.activate(window.box.item)
    }
}
