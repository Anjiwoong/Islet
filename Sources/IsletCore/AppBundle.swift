import AppKit
import UniformTypeIdentifiers

/// 설정에 저장하는 "어떤 앱" 정보의 공통 도우미.
public enum AppBundle {
    /// 앱 번들의 표시 이름 (CFBundleDisplayName → CFBundleName → 파일 이름).
    public static func displayName(at url: URL) -> String {
        let bundle = Bundle(url: url)
        return (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    public static func bundleIdentifier(at url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    /// /Applications 에서 시작하는 앱 선택 패널. 취소하면 빈 배열.
    @MainActor
    public static func chooseApplications(prompt: String = "추가") -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.urls : []
    }
}
