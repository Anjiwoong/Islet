import Foundation
import IsletCore

/// 앱 하나를 찾을 수 있는 이름들: Finder 이름(현지화), 파일 이름, 번들 이름, 한국어·영어 현지화 이름.
/// 예: 카카오톡 → ["카카오톡", "KakaoTalk"], 계산기 → ["계산기", "Calculator"].
public enum AppAliases {
    /// 앱 번들을 읽어 이름 목록을 만든다 (파일을 읽으므로 메인 스레드 밖에서).
    public static func names(for app: InstalledApp) -> [String] {
        let url = app.resolvedURL
        var names = [app.name, url.deletingPathExtension().lastPathComponent, app.url.deletingPathExtension().lastPathComponent]
        if let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) {
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                if let value = info[key] as? String { names.append(value) }
            }
        }
        let resources = url.appendingPathComponent("Contents/Resources")
        if let table = NSDictionary(contentsOf: resources.appendingPathComponent("InfoPlist.loctable")) as? [String: Any] {
            for language in ["ko", "en", "Base"] {
                if let entry = table[language] as? [String: Any] { names += localizedNames(entry) }
            }
        }
        for folder in ["ko.lproj", "en.lproj", "Base.lproj", "English.lproj"] {
            if let entry = NSDictionary(contentsOf: resources.appendingPathComponent(folder).appendingPathComponent("InfoPlist.strings")) as? [String: Any] {
                names += localizedNames(entry)
            }
        }
        return unique(names)
    }

    static func localizedNames(_ entry: [String: Any]) -> [String] {
        ["CFBundleDisplayName", "CFBundleName"].compactMap { entry[$0] as? String }
    }

    /// 빈 것·겹치는 것(대소문자 무시)을 빼고 처음 순서대로.
    static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.compactMap { raw in
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return name
        }
    }
}
