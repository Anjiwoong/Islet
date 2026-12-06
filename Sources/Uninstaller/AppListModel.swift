import Foundation
import IsletCore

/// 앱 삭제 화면 첫 목록: 삭제할 수 있는 앱과 그 크기.
///
/// 목록은 백그라운드에서 `AppCatalog.scan()` 으로 만들고, 크기는 한 앱씩 백그라운드에서 계산해 채운다.
/// 화면이 보이는 동안 앱 폴더(/Applications, ~/Applications)를 지켜보다가 앱이 생기거나 사라지면 다시 불러온다.
@MainActor
final class AppListModel: ObservableObject {
    @Published private(set) var apps: [UninstallableApp] = []
    @Published private(set) var isLoading = false
    @Published var query = ""
    @Published var order: UninstallableApps.SortOrder = .name

    private var loadTask: Task<Void, Never>?
    private var watchers: [DispatchSourceFileSystemObject] = []
    private var pendingReload: DispatchWorkItem?

    /// 지켜볼 앱 폴더 (AppCatalog 의 시스템 아닌 폴더 — 폴더 목록은 AppCatalog 가 정한다).
    private var watchedFolders: [URL] {
        AppCatalog.defaultFolders.filter { !$0.isSystem }.map(\.url)
    }

    var visibleApps: [UninstallableApp] {
        UninstallableApps.filter(apps, query: query, order: order)
    }

    var totalSize: Int64? {
        let sizes = apps.compactMap(\.size)
        return sizes.count == apps.count ? sizes.reduce(0, +) : nil
    }

    /// 화면이 보일 때.
    func activate() {
        startWatching()
        reload()
    }

    /// 화면이 사라질 때. 크기 계산도 멈춘다 (다음에 보일 때 이어서 계산).
    func deactivate() {
        stopWatching()
        loadTask?.cancel()
        loadTask = nil
        isLoading = false
    }

    func reload() {
        loadTask?.cancel()
        isLoading = apps.isEmpty
        let previous = apps
        loadTask = Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                UninstallableApps.make(from: AppCatalog.scan(), previous: previous)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.apps = list
            self.isLoading = false
            // 크기는 하나씩 계산해 채운다 (큰 앱은 수 초 걸릴 수 있다).
            for app in list where app.size == nil {
                let size = await Task.detached(priority: .utility) { LeftoverScanner.diskSize(of: app.url) }.value
                guard !Task.isCancelled else { return }
                if let index = self.apps.firstIndex(where: { $0.path == app.path }) {
                    self.apps[index].size = size
                }
            }
        }
    }

    // MARK: - 폴더 감시

    private func startWatching() {
        guard watchers.isEmpty else { return }
        for folder in watchedFolders {
            let fd = Darwin.open(folder.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .link, .delete], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.scheduleReload() }
            }
            source.setCancelHandler { Darwin.close(fd) }
            source.resume()
            watchers.append(source)
        }
    }

    private func stopWatching() {
        pendingReload?.cancel(); pendingReload = nil
        watchers.forEach { $0.cancel() }
        watchers = []
    }

    /// 설치 도중에는 바뀜이 여러 번 오므로 잠깐 모았다가 한 번 다시 불러온다.
    private func scheduleReload() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }
}
