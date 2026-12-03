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
        self.init(appPath: appURL.path, bundleIdentifier: AppBundle.bundleIdentifier(at: appURL),
                  displayName: AppBundle.displayName(at: appURL), combo: combo)
    }

    public var appURL: URL { URL(fileURLWithPath: appPath) }

    /// 단축키가 겹칠 때 보여 줄 이름.
    public static func ownerName(_ appName: String) -> String { "앱 단축키: \(appName)" }
}
