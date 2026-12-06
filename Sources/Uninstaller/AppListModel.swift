import Foundation
import IsletCore

/// 앱 삭제 화면 첫 목록: 삭제할 수 있는 앱과 그 크기.
///
/// 설치된 앱은 공용 `AppCatalogMonitor` 에서 받는다(앱 폴더와 하위 폴더를 FSEvents 로 지켜보다가 앱이 생기거나 사라지면 다시 훑음).
/// 받은 목록에서 삭제할 수 있는 앱만 백그라운드에서 고르고, 크기는 한 앱씩 백그라운드에서 계산해 채운다.
@MainActor
final class AppListModel: ObservableObject {
    @Published private(set) var apps: [UninstallableApp] = []
    @Published private(set) var isLoading = false
    @Published var query = ""
    @Published var order: UninstallableApps.SortOrder = .name

    private let monitor: AppCatalogMonitor
    private let isListable: @Sendable (InstalledApp) -> Bool
    private var observation: AppCatalogObservation?
    /// 마지막으로 받은 설치된 앱 목록 (새로 고침 때 권한·버전을 다시 보려고 둔다).
    private var installed: [InstalledApp]?
    private var loadTask: Task<Void, Never>?

    init(monitor: AppCatalogMonitor = .shared,
         isListable: @escaping @Sendable (InstalledApp) -> Bool = { UninstallableApps.isListable($0) }) {
        self.monitor = monitor
        self.isListable = isListable
    }

    var visibleApps: [UninstallableApp] {
        UninstallableApps.filter(apps, query: query, order: order)
    }

    var totalSize: Int64? {
        let sizes = apps.compactMap(\.size)
        return sizes.count == apps.count ? sizes.reduce(0, +) : nil
    }

    /// 화면이 보일 때. 처음이면 받기 시작하고, 이미 받은 목록이 있으면 권한·버전을 다시 본다.
    func activate() {
        if observation == nil {
            isLoading = apps.isEmpty
            observation = monitor.observe { [weak self] apps in self?.update(apps) }
        }
        reload()
    }

    /// 화면이 사라질 때. 받기와 크기 계산을 멈춘다 (다음에 보일 때 이어서 계산).
    func deactivate() {
        observation?.cancel()
        observation = nil
        loadTask?.cancel()
        loadTask = nil
        isLoading = false
    }

    /// 앱 폴더를 다시 훑게 하고(바뀌었으면 알려 옴), 지금 가진 목록도 권한·버전을 다시 본다.
    func reload() {
        monitor.refresh()
        if let installed { update(installed) }
    }

    private func update(_ installed: [InstalledApp]) {
        self.installed = installed
        loadTask?.cancel()
        let previous = apps
        let isListable = isListable
        loadTask = Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                UninstallableApps.make(from: installed, previous: previous, isListable: isListable)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.apps = list
            self.isLoading = false
            // 크기는 하나씩 계산해 채운다 (큰 앱은 수 초 걸릴 수 있다). 링크인 앱은 실제 위치를 잰다.
            for app in list where app.size == nil {
                let size = await Task.detached(priority: .utility) { LeftoverScanner.diskSize(of: app.resolvedURL) }.value
                guard !Task.isCancelled else { return }
                if let index = self.apps.firstIndex(where: { $0.path == app.path }) {
                    self.apps[index].size = size
                }
            }
        }
    }
}
