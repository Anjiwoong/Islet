import AppKit
import IsletCore

/// 단축키가 눌렸을 때의 동작: 앞에 있으면 숨기고, 아니면 실행하거나 앞으로 가져온다.
@MainActor
enum AppToggler {
    static func toggle(_ binding: LauncherBinding) {
        if let front = NSWorkspace.shared.frontmostApplication, matches(front, binding) {
            front.hide()
            return
        }
        guard let url = resolveURL(binding) else {
            NSSound.beep()
            return
        }
        // openApplication 은 실행 중인 앱이면 (숨김 해제 포함) 앞으로 가져오고,
        // 창이 하나도 없으면 Dock 클릭처럼 reopen 이벤트를 보내 새 창을 띄운다.
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error { IsletLog.launcher.error("앱 실행 실패 \(url.path, privacy: .private): \(error.localizedDescription, privacy: .public)") }
        }
    }

    private static func matches(_ app: NSRunningApplication, _ binding: LauncherBinding) -> Bool {
        if let bid = binding.bundleIdentifier, let appBID = app.bundleIdentifier {
            return bid == appBID
        }
        return app.bundleURL?.standardizedFileURL == binding.appURL.standardizedFileURL
    }

    /// 저장된 경로에 앱이 없으면 번들 ID 로 다시 찾는다.
    private static func resolveURL(_ binding: LauncherBinding) -> URL? {
        if FileManager.default.fileExists(atPath: binding.appPath) { return binding.appURL }
        if let bid = binding.bundleIdentifier {
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)
        }
        return nil
    }
}
