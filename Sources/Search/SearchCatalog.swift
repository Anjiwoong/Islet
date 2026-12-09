import AppKit
import IsletCore

/// 검색 대상 목록: 설치된 앱(+한국어·영어 이름), Islet·시스템 명령, 열린 창.
///
/// 앱 목록은 검색창이 열려 있는 동안만 앱 폴더를 지켜본다(닫으면 감시를 멈춤). 앱 이름 목록은 한 번 읽어 기억한다.
@MainActor
final class SearchCatalog {
    private(set) var apps: [InstalledApp] = []
    private(set) var commands: [SearchCommand] = []
    private(set) var windows: [SearchWindow] = []
    private var aliases: [String: [String]] = [:]
    private var observation: AppCatalogObservation?
    private var aliasTask: Task<Void, Never>?
    private var windowTask: Task<Void, Never>?

    /// 목록이 바뀌면 (검색 결과 다시 만들기).
    var onChange: () -> Void = {}

    func names(for app: InstalledApp) -> [String] {
        aliases[app.path] ?? [app.name]
    }

    static func key(for app: InstalledApp) -> String {
        "app:" + (app.bundleIdentifier ?? app.path)
    }

    /// 검색창을 열 때.
    func open(commands: [SearchCommand], loadWindows: (@Sendable () async -> [SearchWindow])?) {
        self.commands = commands
        windows = []
        apps = AppCatalogMonitor.shared.apps
        updateAliases()
        observation = AppCatalogMonitor.shared.observe { [weak self] apps in
            guard let self, apps != self.apps else { return }
            self.apps = apps
            self.updateAliases()
            self.onChange()
        }
        AppCatalogMonitor.shared.refresh()
        windowTask?.cancel()
        if let loadWindows {
            windowTask = Task { [weak self] in
                let list = await loadWindows()
                guard !Task.isCancelled, let self else { return }
                self.windows = list
                self.onChange()
            }
        }
    }

    /// 검색창을 닫을 때: 감시·창 목록 읽기를 멈춘다.
    func close() {
        observation?.cancel()
        observation = nil
        windowTask?.cancel()
        windowTask = nil
        windows = []
    }

    /// 아직 이름 목록을 읽지 않은 앱만 백그라운드에서 읽는다.
    private func updateAliases() {
        let missing = apps.filter { aliases[$0.path] == nil }
        guard !missing.isEmpty, aliasTask == nil else { return }
        aliasTask = Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) {
                missing.map { ($0.path, AppAliases.names(for: $0)) }
            }.value
            guard let self else { return }
            for (path, names) in read { self.aliases[path] = names }
            self.aliasTask = nil
            self.onChange()
            self.updateAliases()
        }
    }

    /// 학습 기록의 키로 결과 항목을 되살린다 (검색어 없이 열었을 때 '자주 쓰는 항목').
    func item(forKey key: String, includeCommands: Bool) -> SearchItem? {
        if key.hasPrefix("app:") {
            guard let app = apps.first(where: { Self.key(for: $0) == key }) else { return nil }
            return SearchItem(id: key, kind: .app, title: app.name, subtitle: SearchModel.displayPath(app.path), icon: .file(app.path),
                              action: .openApp(app.url), revealURL: app.url)
        }
        if key.hasPrefix("cmd:"), includeCommands {
            let id = String(key.dropFirst(4))
            guard let command = commands.first(where: { $0.id == id }) else { return nil }
            return SearchItem(id: key, kind: command.isSystem ? .system : .command, title: command.title, subtitle: command.subtitle,
                              icon: .symbol(command.symbol, command.isSystem ? .gray : .accentColor), action: .run(command.run))
        }
        if key.hasPrefix("file:") {
            let path = String(key.dropFirst(5))
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return nil }
            let url = URL(fileURLWithPath: path)
            return SearchItem(id: key, kind: isDirectory.boolValue ? .folder : .file, title: FileManager.default.displayName(atPath: path),
                              subtitle: SearchModel.displayPath((path as NSString).deletingLastPathComponent), icon: .file(path),
                              action: .open(url), revealURL: url)
        }
        return nil
    }

    #if DEBUG
    /// 스냅샷용: 목록을 바로 채운다 (감시 없이).
    func fillForSnapshot(apps: [InstalledApp], commands: [SearchCommand]) {
        self.apps = apps
        self.commands = commands
        for app in apps { aliases[app.path] = AppAliases.names(for: app) }
    }
    #endif
}
