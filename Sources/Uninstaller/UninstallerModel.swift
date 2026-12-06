import AppKit
import Foundation

@MainActor
final class UninstallerModel: ObservableObject {
    @Published private(set) var app: AppIdentity?
    @Published private(set) var refusal: UninstallPolicy.Refusal?
    @Published private(set) var leftovers: [Leftover] = []
    @Published var selected: Set<URL> = []
    @Published private(set) var isScanning = false
    @Published private(set) var isTrashing = false
    @Published var message: String?

    private let scanner: LeftoverScanner
    private var scanTask: Task<Void, Never>?

    init(scanner: LeftoverScanner = LeftoverScanner()) {
        self.scanner = scanner
    }

    var runningApp: NSRunningApplication? {
        guard let bid = app?.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bid).first
    }

    var selectedSize: Int64 {
        leftovers.filter { selected.contains($0.url) }.compactMap(\.size).reduce(0, +)
    }

    func load(appURL: URL) {
        message = nil
        guard let identity = AppIdentity(appURL: appURL) else {
            app = AppIdentity(url: appURL, bundleIdentifier: nil, names: [])
            refusal = .notAnApp
            leftovers = []
            return
        }
        app = identity
        refusal = UninstallPolicy.refusal(for: identity)
        rescan()
    }

    func clear() {
        scanTask?.cancel()
        app = nil
        refusal = nil
        leftovers = []
        selected = []
        message = nil
    }

    func rescan() {
        guard let app, refusal == nil else { leftovers = []; selected = []; return }
        scanTask?.cancel()
        isScanning = true
        let scanner = scanner
        scanTask = Task { [weak self] in
            let found = await Task.detached { scanner.scan(app).filter { FileManager.default.fileExists(atPath: $0.url.path) } }.value
            guard let self, !Task.isCancelled else { return }
            self.leftovers = found
            // 다른 앱 데이터일 수 있는 항목(번들 ID 로 시작·실행 파일 이름 일치)은 기본으로 체크하지 않는다.
            var selected = Set(found.filter(\.selectedByDefault).map(\.url))
            // 관리자 권한으로 설치된 앱(App Store 앱 등)은 사용자 권한으로 옮길 수 없다 — 관련 파일만 정리하게 둔다.
            if !UninstallableApps.canTrashWithCurrentUser(app.url) {
                selected.remove(app.url)
                if let link = app.linkURL { selected.remove(link) }
                self.message = "이 앱은 관리자 권한으로 설치돼 있어 여기서 휴지통으로 옮길 수 없습니다. 앱 본체는 Finder 에서 지우고, 여기서는 관련 파일만 정리하세요."
            }
            self.selected = selected
            self.isScanning = false
            // 용량은 하나씩 백그라운드에서 계산해 채운다.
            for item in found {
                let size = await Task.detached { LeftoverScanner.diskSize(of: item.url) }.value
                guard !Task.isCancelled else { return }
                if let index = self.leftovers.firstIndex(where: { $0.url == item.url }) {
                    self.leftovers[index].size = size
                }
            }
        }
    }

    /// 체크한 항목만 휴지통으로 (NSWorkspace.recycle — 영구 삭제하지 않음).
    func moveSelectedToTrash() {
        guard refusal == nil, !selected.isEmpty else { return }
        if runningApp != nil {
            message = "앱이 실행 중입니다. 먼저 종료해 주세요."
            return
        }
        let urls = leftovers.map(\.url).filter { selected.contains($0) }
        isTrashing = true
        NSWorkspace.shared.recycle(urls) { [weak self] trashed, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isTrashing = false
                let failed = urls.count - trashed.count
                if let error, failed > 0 {
                    self.message = "\(trashed.count)개를 휴지통으로 옮겼고 \(failed)개는 실패했습니다: \(error.localizedDescription)"
                } else {
                    self.message = "\(trashed.count)개 항목을 휴지통으로 옮겼습니다. Finder 의 휴지통에서 되살릴 수 있습니다."
                }
                if trashed.keys.contains(where: { $0.standardizedFileURL == self.app?.url.standardizedFileURL }) {
                    // 앱 본체가 지워졌으면 남은 파일만 다시 보여 준다.
                    self.leftovers.removeAll { trashed.keys.contains($0.url) }
                    self.selected.subtract(trashed.keys)
                } else {
                    self.rescan()
                }
            }
        }
    }

    func quitRunningApp() {
        runningApp?.terminate()
        objectWillChange.send()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.objectWillChange.send() }
    }
}
