import Foundation
import IsletCore

/// 앱 삭제 화면 목록의 한 줄.
public struct UninstallableApp: Identifiable, Hashable, Sendable {
    public var id: String { path }
    /// 앱 폴더에서 찾은 경로 (심볼릭 링크면 링크 자신).
    public let path: String
    /// 링크를 푼 실제 번들 경로 (링크가 아니면 `path`).
    public let resolvedPath: String
    public let name: String
    public let bundleIdentifier: String?
    /// CFBundleShortVersionString (없으면 CFBundleVersion).
    public let version: String?
    /// 앱 번들의 디스크 사용량(바이트). 계산 전이면 nil.
    public var size: Int64?

    public init(path: String, name: String, bundleIdentifier: String?, version: String? = nil, size: Int64? = nil,
                resolvedPath: String? = nil) {
        self.path = path
        self.resolvedPath = resolvedPath ?? path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.size = size
    }

    public var url: URL { URL(fileURLWithPath: path) }
    public var resolvedURL: URL { URL(fileURLWithPath: resolvedPath) }
    public var isLink: Bool { resolvedPath != path }
}

/// 삭제할 수 있는 앱 목록을 만드는 순수 로직 (거르기·검색·정렬 — 테스트 대상).
public enum UninstallableApps {
    public enum SortOrder: String, CaseIterable, Sendable {
        case name, size

        public var title: String {
            switch self {
            case .name: "이름순"
            case .size: "크기순"
            }
        }
    }

    /// 목록에 보여도 되는 앱인지.
    /// - 시스템 폴더에서 찾은 앱, 링크를 풀면 /System 아래인 앱(`InstalledApp.isSystem`)은 뺀다.
    /// - 직접 골랐을 때 거절하는 앱(/System 아래, Apple 기본 앱 `com.apple.*`, Islet 자신)은 `UninstallPolicy` 그대로 뺀다.
    /// - 지금 사용자 권한으로 휴지통에 옮길 수 없는 앱(`canTrash` 가 false)은 뺀다. 링크인 앱은 실제 앱과 링크를 모두 본다.
    ///   삭제는 `NSWorkspace.recycle` 로 사용자 권한 안에서만 하고 관리자 권한을 요청하지 않으므로, 관리자 권한으로 설치된
    ///   (root 소유) 앱 — App Store 로 받은 앱이 흔히 그렇다 — 은 목록에 넣어도 지울 수 없어 뺀다.
    public static func isListable(_ app: InstalledApp,
                                  isletBundleURL: URL = Bundle.main.bundleURL,
                                  isletBundleID: String = "com.islet.app",
                                  canTrash: (URL) -> Bool = canTrashWithCurrentUser) -> Bool {
        if app.isSystem { return false }
        let identity = AppIdentity(url: app.resolvedURL, bundleIdentifier: app.bundleIdentifier, names: [app.name],
                                   linkURL: app.isLink ? app.url : nil)
        if UninstallPolicy.refusal(for: identity, isletBundleURL: isletBundleURL, isletBundleID: isletBundleID) != nil { return false }
        return canTrash(app.resolvedURL) && (!app.isLink || canTrash(app.url))
    }

    /// 앱 번들을 지금 사용자 권한으로 옮길 수 있는지.
    /// 들어 있는 폴더에 쓸 수 있어야 하고(스티키 비트 포함 — `isDeletableFile`), 번들 폴더를 다른 곳으로 옮기려면
    /// 번들 자신에도 쓸 수 있어야 한다(root 소유로 설치된 앱, SIP·읽기 전용 볼륨의 앱은 여기서 걸러진다).
    public static func canTrashWithCurrentUser(_ url: URL) -> Bool {
        let fm = FileManager.default
        let path = url.path
        return fm.isDeletableFile(atPath: path) && fm.isWritableFile(atPath: path)
    }

    /// 검색어와 정렬을 적용한다.
    /// - 검색: 이름·번들 ID 에 대소문자 구분 없이 포함되는지 (앞뒤 공백 무시).
    /// - 이름순: Finder 와 같은 자연 정렬. 크기순: 큰 것부터, 아직 계산 전인 앱은 뒤로(그 안에서는 이름순).
    public static func filter(_ apps: [UninstallableApp], query: String, order: SortOrder) -> [UninstallableApp] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let filtered = q.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(q) || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(q) ?? false)
        }
        func byName(_ a: UninstallableApp, _ b: UninstallableApp) -> Bool {
            let c = a.name.localizedStandardCompare(b.name)
            return c == .orderedSame ? a.path < b.path : c == .orderedAscending
        }
        switch order {
        case .name:
            return filtered.sorted(by: byName)
        case .size:
            return filtered.sorted { a, b in
                switch (a.size, b.size) {
                case let (x?, y?): return x == y ? byName(a, b) : x > y
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return byName(a, b)
                }
            }
        }
    }

    /// 설치된 앱 목록에서 보여 줄 앱만 골라 목록 항목으로 만든다. 크기는 이전 결과(`previous`)에서
    /// 경로·버전이 같은 앱의 값을 이어받는다 (다시 불러와도 크기를 처음부터 계산하지 않게).
    public static func make(from installed: [InstalledApp], previous: [UninstallableApp] = [],
                            version: (URL) -> String? = bundleVersion,
                            isListable: (InstalledApp) -> Bool = { isListable($0) }) -> [UninstallableApp] {
        let old = Dictionary(previous.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        return installed.filter(isListable).map { app in
            let v = version(app.resolvedURL)
            let size = old[app.path].flatMap { $0.version == v && $0.resolvedPath == app.resolvedPath ? $0.size : nil }
            return UninstallableApp(path: app.path, name: app.name, bundleIdentifier: app.bundleIdentifier, version: v, size: size,
                                    resolvedPath: app.resolvedPath)
        }
    }

    /// Info.plist 를 직접 읽는다 (`Bundle` 은 캐시돼서 앱을 업데이트해도 옛 버전이 남을 수 있다).
    public static func bundleVersion(_ url: URL) -> String? {
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        let v = (info?["CFBundleShortVersionString"] as? String) ?? (info?["CFBundleVersion"] as? String)
        return v?.trimmingCharacters(in: .whitespaces).isEmpty == false ? v : nil
    }
}
