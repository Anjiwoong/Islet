import Foundation
import IsletCore

/// 삭제 대상 앱의 식별 정보.
public struct AppIdentity: Equatable, Sendable {
    /// 실제 앱 번들 위치 (링크를 골랐으면 푼 경로 — 이것을 지운다).
    public var url: URL
    /// 사용자가 고른 것이 앱을 가리키는 심볼릭 링크였으면 그 링크 (실제 앱과 함께 지울 후보).
    public var linkURL: URL?
    public var bundleIdentifier: String?
    /// 이름 후보 (CFBundleName, CFBundleDisplayName, .app 파일 이름) — 중복 제거.
    public var names: [String]
    /// 실행 파일 이름 (CFBundleExecutable). 여러 앱이 같은 이름을 쓰기도 해서(예: 공통 런타임 이름) 따로 둔다.
    public var executableName: String?

    public init(url: URL, bundleIdentifier: String?, names: [String], executableName: String? = nil, linkURL: URL? = nil) {
        self.url = url
        self.linkURL = linkURL
        self.bundleIdentifier = bundleIdentifier
        var seen = Set<String>()
        self.names = names
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        let exec = executableName?.trimmingCharacters(in: .whitespaces)
        self.executableName = (exec?.isEmpty == false && !seen.contains(exec!.lowercased())) ? exec : nil
    }

    /// 앱(또는 앱을 가리키는 링크)에서 만든다. 링크면 실제 위치로 풀어 그 번들을 대상으로 삼고 링크는 `linkURL` 에 둔다
    /// (링크만 지우고 실제 앱이 남거나, 링크 이름만 보고 엉뚱한 것을 지우지 않게).
    public init?(appURL: URL) {
        let isLink = AppBundle.isSymbolicLink(appURL)
        let target = isLink ? AppBundle.resolvedURL(appURL) : appURL
        guard let bundle = Bundle(url: target) else { return nil }
        let info = bundle.infoDictionary ?? [:]
        self.init(url: target, bundleIdentifier: bundle.bundleIdentifier, names: [
            info["CFBundleName"] as? String,
            info["CFBundleDisplayName"] as? String,
            target.deletingPathExtension().lastPathComponent,
            isLink ? appURL.deletingPathExtension().lastPathComponent : nil,
        ].compactMap { $0 }, executableName: info["CFBundleExecutable"] as? String,
                  linkURL: isLink ? appURL.standardizedFileURL : nil)
    }
}

/// 찾은 관련 파일 하나.
public struct Leftover: Identifiable, Hashable, Sendable {
    public enum Reason: String, Sendable {
        case appBundle = "앱 본체"
        /// 앱 폴더에 있던, 실제 앱을 가리키는 심볼릭 링크.
        case appLink = "앱을 가리키는 링크"
        /// 번들 ID 와 정확히 같은 이름 (com.foo.App, com.foo.App.plist, .savedState, TEAMID.com.foo.App 등).
        case bundleID = "번들 ID 일치"
        /// 번들 ID 로 시작하는 다른 이름 (com.foo.App.helper, com.foo.App.canary …). 같은 회사의 다른 앱일 수 있다.
        case bundleIDPrefix = "번들 ID 로 시작"
        case name = "이름 일치"
        /// 실행 파일 이름과 같은 폴더. 같은 실행 파일 이름을 쓰는 다른 앱의 것일 수 있다.
        case executableName = "실행 파일 이름 일치"

        /// 다른 앱 데이터일 수 있어 기본으로 체크하지 않는 항목.
        public var mayBelongToOtherApp: Bool { self == .bundleIDPrefix || self == .executableName }
    }

    public var id: URL { url }
    public var url: URL
    public var reason: Reason
    /// 디스크 사용량(바이트). 계산 전이면 nil.
    public var size: Int64?

    /// 기본으로 체크할지 (다른 앱 데이터일 수 있는 항목은 사용자가 직접 고른다).
    public var selectedByDefault: Bool { !reason.mayBelongToOtherApp }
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
        if let link = app.linkURL, seen.insert(link.standardizedFileURL.path).inserted {
            result.append(Leftover(url: link, reason: .appLink))
        }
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

    /// 번들 ID 바로 뒤에 붙어도 '그 앱 것'으로 보는 꼬리 (정확한 일치로 친다).
    static let exactSuffixes = [".plist", ".savedstate", ".binarycookies"]

    /// 파일/폴더 이름 하나가 앱과 관련 있는지.
    ///
    /// 번들 ID `com.foo.App` 기준
    /// - 정확한 일치(`.bundleID`, 기본 체크): `com.foo.App`, `com.foo.App.plist`, `com.foo.App.savedState`,
    ///   `com.foo.App.binarycookies`, `com.foo.App.3A1B-2C.plist`(ByHost 하드웨어 ID), `TEAMID.com.foo.App`, `group.com.foo.App`
    /// - 번들 ID 로 시작(`.bundleIDPrefix`, 기본 체크 해제): `com.foo.App.helper`, `com.foo.App.canary.plist`,
    ///   `TEAMID.com.foo.App.shared` — 같은 회사의 다른 앱(예: 미리보기판)일 수 있다
    /// - `com.foo.AppStore` 처럼 접두사만 같은 다른 이름은 일치하지 않는다.
    public static func match(entry: String, app: AppIdentity, allowNameMatch: Bool) -> Leftover.Reason? {
        let lower = entry.lowercased()
        if let bid = app.bundleIdentifier?.lowercased(), !bid.isEmpty {
            if lower == bid || exactSuffixes.contains(where: { lower == bid + $0 }) { return .bundleID }
            if lower.hasPrefix(bid + ".") {
                let rest = lower.dropFirst(bid.count + 1)
                // ByHost: com.foo.App.<하드웨어 ID>.plist
                if rest.hasSuffix(".plist") {
                    let middle = rest.dropLast(".plist".count)
                    if middle.count >= 6, middle.allSatisfy({ $0.isHexDigit || $0 == "-" }) { return .bundleID }
                }
                return .bundleIDPrefix
            }
            // Group Containers: "TEAMID.com.foo.App", "group.com.foo.App" (정확) / "TEAMID.com.foo.App.shared" (접두)
            if let range = lower.range(of: "." + bid) {
                let after = lower[range.upperBound...]
                if after.isEmpty { return .bundleID }
                if after.hasPrefix(".") { return .bundleIDPrefix }
            }
        }
        if allowNameMatch {
            // 이름은 너무 흔한 짧은 이름(예: "Go")을 피하려고 3자 이상, 정확히 일치할 때만.
            let base = (entry as NSString).deletingPathExtension.lowercased()
            func same(_ name: String) -> Bool { name.count >= 3 && (name.lowercased() == lower || name.lowercased() == base) }
            if app.names.contains(where: same) { return .name }
            if let exec = app.executableName, same(exec) { return .executableName }
        }
        return nil
    }

    /// 파일·폴더의 디스크 사용량. 심볼릭 링크는 따라가지 않는다 (링크 자신은 0 — 링크인 앱은 실제 위치로 잴 것).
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
        let path = AppBundle.resolvedURL(app.url).path
        if app.bundleIdentifier == isletBundleID || path == AppBundle.resolvedURL(isletBundleURL).path {
            return .islet
        }
        // 링크를 풀면 /System 아래(Cryptex 의 Safari 등)인 앱도 시스템 앱이다.
        if AppBundle.isSystemPath(path) || app.bundleIdentifier?.lowercased().hasPrefix("com.apple.") == true {
            return .systemApp
        }
        return nil
    }
}
