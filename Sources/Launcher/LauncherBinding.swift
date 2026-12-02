import Foundation
import IsletCore

/// "이 단축키 → 이 앱" 한 줄.
public struct LauncherBinding: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// 앱 번들 경로 (예: /Applications/Safari.app).
    public var appPath: String
    /// 앱이 이동했을 때 다시 찾기 위한 번들 ID.
    public var bundleIdentifier: String?
    public var displayName: String
    /// nil 이면 아직 단축키를 지정하지 않은 상태.
    public var combo: KeyCombo?

    public init(id: UUID = UUID(), appPath: String, bundleIdentifier: String?, displayName: String, combo: KeyCombo? = nil) {
        self.id = id
        self.appPath = appPath
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.combo = combo
    }

    public init(appURL: URL, combo: KeyCombo? = nil) {
        let bundle = Bundle(url: appURL)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        self.init(appPath: appURL.path, bundleIdentifier: bundle?.bundleIdentifier, displayName: name, combo: combo)
    }

    public var appURL: URL { URL(fileURLWithPath: appPath) }
}
