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

    /// 심볼릭 링크를 모두 푼 실제 위치 (`realpath`). 없는 경로면 정리한 경로 그대로.
    /// 예: /Applications/Safari.app → /System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app
    public static func resolvedURL(_ url: URL) -> URL {
        let path = url.standardizedFileURL.path
        guard let resolved = realpath(path, nil) else { return url.standardizedFileURL }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }

    /// 경로의 마지막 항목 자체가 심볼릭 링크인지 (따라가지 않고 본다).
    public static func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    /// macOS 가 지키는 시스템 위치(/System 아래 — SIP, Cryptex 의 Safari 등)인지. 링크는 풀어서 넘길 것.
    /// /System/Volumes/Data 는 사용자 데이터 볼륨이라 시스템 위치로 보지 않는다.
    public static func isSystemPath(_ path: String) -> Bool {
        path.hasPrefix("/System/") && !path.hasPrefix("/System/Volumes/Data/")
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
