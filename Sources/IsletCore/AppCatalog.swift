import AppKit

/// 설치된 앱 하나 (설정 창 '앱' 페이지 목록의 한 줄).
public struct InstalledApp: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleIdentifier: String?
    /// 시스템 앱(/System/Applications 등)인지.
    public let isSystem: Bool

    public init(path: String, name: String, bundleIdentifier: String?, isSystem: Bool = false) {
        self.path = path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.isSystem = isSystem
    }

    public var url: URL { URL(fileURLWithPath: path) }

    /// 저장된 설정(경로·번들 ID)이 이 앱을 가리키는지. 번들 ID 가 둘 다 있으면 번들 ID 로, 아니면 경로로 비교한다.
    public func matches(path otherPath: String, bundleIdentifier otherBID: String?) -> Bool {
        AppBundle.sameApp(path: path, bundleIdentifier: bundleIdentifier, otherPath: otherPath, otherBundleIdentifier: otherBID)
    }
}

public extension AppBundle {
    /// 두 (경로, 번들 ID) 가 같은 앱인지.
    static func sameApp(path: String, bundleIdentifier: String?, otherPath: String, otherBundleIdentifier: String?) -> Bool {
        if let a = bundleIdentifier, let b = otherBundleIdentifier { return a == b }
        return URL(fileURLWithPath: path).standardizedFileURL.path == URL(fileURLWithPath: otherPath).standardizedFileURL.path
    }
}

/// /Applications, ~/Applications, 시스템 앱 폴더를 훑어 설치된 앱 목록을 만든다.
public enum AppCatalog {
    public struct Folder: Sendable {
        public let url: URL
        public let isSystem: Bool
    }

    public static var defaultFolders: [Folder] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            Folder(url: URL(fileURLWithPath: "/Applications"), isSystem: false),
            Folder(url: home.appendingPathComponent("Applications"), isSystem: false),
            Folder(url: URL(fileURLWithPath: "/System/Applications"), isSystem: true),
            Folder(url: URL(fileURLWithPath: "/System/Library/CoreServices/Applications"), isSystem: true),
        ]
    }

    /// 앱 폴더 밖에 있지만 사용자가 직접 쓰는 시스템 앱 (허용 목록, 모두 시스템 앱으로 표시).
    /// /System/Library/CoreServices 에는 사용자에게 보이면 안 되는 내부 앱이 많아 폴더를 통째로 훑지 않고 하나씩 더한다.
    static let extraSystemApps: [URL] = [
        URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
    ]

    /// 폴더를 훑는다 (앱이 아닌 하위 폴더는 2단계까지: /Applications/Utilities, 'Adobe …/' 등).
    /// 폴더 밖의 허용 목록 시스템 앱(Finder 등)도 더한다.
    /// 같은 번들 ID 가 여러 곳에 있으면 먼저 찾은 것(사용자 폴더 우선)만 남긴다. 이름순 정렬.
    public static func scan(folders: [Folder] = defaultFolders, fileManager: FileManager = .default) -> [InstalledApp] {
        scan(folders: folders, extraSystemApps: extraSystemApps, fileManager: fileManager)
    }

    static func scan(folders: [Folder], extraSystemApps: [URL], fileManager: FileManager = .default) -> [InstalledApp] {
        var result: [InstalledApp] = []
        var seenBIDs = Set<String>()
        var seenPaths = Set<String>()

        func add(_ item: URL, isSystem: Bool) {
            let path = item.standardizedFileURL.path
            guard seenPaths.insert(path).inserted else { return }
            let bid = AppBundle.bundleIdentifier(at: item)
            if let bid, !seenBIDs.insert(bid).inserted { return }
            result.append(InstalledApp(path: path, name: displayName(item), bundleIdentifier: bid, isSystem: isSystem))
        }

        func visit(_ dir: URL, depth: Int, isSystem: Bool) {
            guard let items = try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                                                                   options: [.skipsHiddenFiles]) else { return }
            for item in items {
                if item.pathExtension == "app" {
                    add(item, isSystem: isSystem)
                } else if depth < 2, (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    visit(item, depth: depth + 1, isSystem: isSystem)
                }
            }
        }
        for folder in folders { visit(folder.url, depth: 1, isSystem: folder.isSystem) }
        for app in extraSystemApps where app.pathExtension == "app" {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: app.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            add(app, isSystem: true)
        }
        return sort(result, by: .name)
    }

    /// Finder 와 같은 (현지화된) 이름, ".app" 제외.
    public static func displayName(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    public enum SortOrder: String, CaseIterable, Sendable {
        case name, configuredFirst

        public var title: String {
            switch self {
            case .name: "이름순"
            case .configuredFirst: "설정된 앱 먼저"
            }
        }
    }

    /// 검색어·필터·정렬을 적용한다 (순수 함수 — 테스트 대상).
    public static func filter(_ apps: [InstalledApp], query: String, onlyConfigured: Bool,
                              isConfigured: (InstalledApp) -> Bool, order: SortOrder) -> [InstalledApp] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let filtered = apps.filter { app in
            if onlyConfigured && !isConfigured(app) { return false }
            guard !q.isEmpty else { return true }
            return app.name.localizedCaseInsensitiveContains(q)
                || (app.bundleIdentifier?.localizedCaseInsensitiveContains(q) ?? false)
        }
        switch order {
        case .name:
            return sort(filtered, by: .name)
        case .configuredFirst:
            let byName = sort(filtered, by: .name)
            return byName.filter(isConfigured) + byName.filter { !isConfigured($0) }
        }
    }

    static func sort(_ apps: [InstalledApp], by order: SortOrder) -> [InstalledApp] {
        apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
