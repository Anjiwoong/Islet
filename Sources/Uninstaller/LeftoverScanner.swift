import Foundation

/// 삭제 대상 앱의 식별 정보.
public struct AppIdentity: Equatable, Sendable {
    public var url: URL
    public var bundleIdentifier: String?
    /// 이름 후보 (CFBundleName, CFBundleDisplayName, 실행 파일 이름, .app 파일 이름) — 중복 제거.
    public var names: [String]

    public init(url: URL, bundleIdentifier: String?, names: [String]) {
        self.url = url
        self.bundleIdentifier = bundleIdentifier
        var seen = Set<String>()
        self.names = names
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    public init?(appURL: URL) {
        guard let bundle = Bundle(url: appURL) else { return nil }
        let info = bundle.infoDictionary ?? [:]
        self.init(url: appURL, bundleIdentifier: bundle.bundleIdentifier, names: [
            info["CFBundleName"] as? String,
            info["CFBundleDisplayName"] as? String,
            info["CFBundleExecutable"] as? String,
            appURL.deletingPathExtension().lastPathComponent,
        ].compactMap { $0 })
    }
}

/// 찾은 관련 파일 하나.
public struct Leftover: Identifiable, Hashable, Sendable {
    public enum Reason: String, Sendable {
        case appBundle = "앱 본체"
        case bundleID = "번들 ID 일치"
        case name = "이름 일치"
    }

    public var id: URL { url }
    public var url: URL
    public var reason: Reason
    /// 디스크 사용량(바이트). 계산 전이면 nil.
    public var size: Int64?
}

/// ~/Library 에서 앱의 관련 파일을 찾는다.
public struct LeftoverScanner: Sendable {
    /// 검사할 ~/Library 하위 폴더와 이름 매칭 허용 여부.
    /// 이름 매칭은 "Application Support/Slack" 처럼 앱 이름 폴더를 쓰는 곳에서만 (정확히 일치할 때만) 허용한다.
    static let locations: [(path: String, allowNameMatch: Bool)] = [
        ("Application Support", true),
        ("Application Scripts", false),
        ("Caches", true),
        ("Containers", false),
        ("Group Containers", false),
        ("Preferences", false),
        ("Preferences/ByHost", false),
        ("Saved Application State", false),
        ("LaunchAgents", false),
        ("HTTPStorages", false),
        ("WebKit", false),
        ("Cookies", false),
        ("Logs", true),
        ("Application Support/CrashReporter", false),
    ]

    public var libraryURL: URL

    public init(libraryURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")) {
        self.libraryURL = libraryURL
    }

    /// 앱 본체를 포함한 관련 파일 목록 (용량 미계산).
    public func scan(_ app: AppIdentity) -> [Leftover] {
        var result = [Leftover(url: app.url, reason: .appBundle)]
        var seen: Set<String> = [app.url.standardizedFileURL.path]
        let fm = FileManager.default
        for location in Self.locations {
            let dir = libraryURL.appendingPathComponent(location.path)
            guard let entries = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            for entry in entries {
                guard let reason = Self.match(entry: entry, app: app, allowNameMatch: location.allowNameMatch) else { continue }
                let url = dir.appendingPathComponent(entry)
                if seen.insert(url.standardizedFileURL.path).inserted {
                    result.append(Leftover(url: url, reason: reason))
                }
            }
        }
        return result
    }

    /// 파일/폴더 이름 하나가 앱과 관련 있는지.
    ///
    /// 번들 ID `com.foo.App` 기준 일치 예:
    /// `com.foo.App`, `com.foo.App.plist`, `com.foo.App.savedState`, `com.foo.App.helper`,
    /// `com.foo.App.ABC123.plist`(ByHost), `TEAMID.com.foo.App`, `group.com.foo.App`(Group Containers).
    /// `com.foo.AppStore` 처럼 접두사만 같은 다른 앱은 일치하지 않는다.
    public static func match(entry: String, app: AppIdentity, allowNameMatch: Bool) -> Leftover.Reason? {
        let lower = entry.lowercased()
        if let bid = app.bundleIdentifier?.lowercased(), !bid.isEmpty {
            if lower == bid || lower.hasPrefix(bid + ".") { return .bundleID }
            // Group Containers: "TEAMID.com.foo.App", "group.com.foo.App", "TEAMID.com.foo.App.shared"
            if let range = lower.range(of: "." + bid) {
                let after = lower[range.upperBound...]
                if after.isEmpty || after.hasPrefix(".") { return .bundleID }
            }
        }
        if allowNameMatch {
            // 이름은 너무 흔한 짧은 이름(예: "Go")을 피하려고 3자 이상, 정확히 일치할 때만.
            let base = (entry as NSString).deletingPathExtension.lowercased()
            if app.names.contains(where: { $0.count >= 3 && ($0.lowercased() == lower || $0.lowercased() == base) }) {
                return .name
            }
        }
        return nil
    }

    /// 파일·폴더의 디스크 사용량. 심볼릭 링크는 따라가지 않는다.
    public static func diskSize(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isSymbolicLink == true { return 0 }
        if values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true })
        while let child = enumerator?.nextObject() as? URL {
            guard let v = try? child.resourceValues(forKeys: keys), v.isDirectory != true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }
}

/// 삭제 가능 여부 판단.
public enum UninstallPolicy {
    public enum Refusal: Equatable, Sendable {
        case systemApp
        case islet
        case notAnApp

        public var message: String {
            switch self {
            case .systemApp: "macOS 시스템 앱(Apple 기본 앱)은 삭제할 수 없습니다."
            case .islet: "Islet 자신은 여기서 삭제할 수 없습니다."
            case .notAnApp: ".app 번들이 아닙니다."
            }
        }
    }

    public static func refusal(for app: AppIdentity, isletBundleURL: URL = Bundle.main.bundleURL,
                               isletBundleID: String = "com.islet.app") -> Refusal? {
        guard app.url.pathExtension.lowercased() == "app" else { return .notAnApp }
        let path = app.url.standardizedFileURL.resolvingSymlinksInPath().path
        if app.bundleIdentifier == isletBundleID || path == isletBundleURL.standardizedFileURL.resolvingSymlinksInPath().path {
            return .islet
        }
        if path.hasPrefix("/System/") || app.bundleIdentifier?.lowercased().hasPrefix("com.apple.") == true {
            return .systemApp
        }
        return nil
    }
}
