import AppKit
import IsletCore
import Launcher
import InputSource
import Window
import AppSwitcher
import Uninstaller
import KeepAwake
import Island
import KeyboardClean

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let general = GeneralFeature()
    let launcher = LauncherFeature()
    let inputSource = InputSourceFeature()
    let keepAwake = KeepAwakeFeature()
    let keyboardClean = KeyboardCleanFeature()
    let island = IslandFeature()
    lazy var apps = AppsFeature(launcher: launcher.store, inputSource: inputSource.store)

    /// 시작·종료 순서. 설정 창 사이드바 배치는 SettingsLayout 이 정한다.
    lazy var features: [IsletFeature] = [
        general,
        apps,
        launcher,
        inputSource,
        WindowFeature(),
        AppSwitcherFeature(),
        UninstallerFeature(),
        keepAwake,
        keyboardClean,
        island,
    ]

    private var statusItem: NSStatusItem!
    private lazy var settingsWindow = SettingsWindowController(features: features)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 메뉴바 상주 앱이므로 창이 없어도 시스템이 자동 종료(automatic/sudden termination)하지 않게 한다.
        ProcessInfo.processInfo.disableAutomaticTermination("Islet 은 메뉴바에 상주하는 앱입니다")
        ProcessInfo.processInfo.disableSuddenTermination()
        general.permissionUsage = Self.permissionUsage(features)
        if let dir = Snapshot.directory {
            renderSnapshots(to: dir)
            NSApp.terminate(nil)
            return
        }
        setUpStatusItem()
        features.filter(\.isImplemented).forEach { $0.start() }
        NotificationCenter.default.addObserver(forName: IsletSettingsNavigation.openPage, object: nil, queue: .main) { [weak self] note in
            let page = note.userInfo?[IsletSettingsNavigation.pageKey] as? String
            let appPath = note.userInfo?[IsletSettingsNavigation.appPathKey] as? String
            MainActor.assumeIsolated { self?.showSettings(page: page, appPath: appPath) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        features.forEach { $0.stop() }
    }

    /// Finder 등에서 이미 실행 중인 Islet 을 다시 열면 설정 창을 보여 준다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private static let defaultSymbol = "capsule.portrait.fill"

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()
        NotificationCenter.default.addObserver(forName: IsletFeatureStatus.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusIcon() }
        }
    }

    /// 상태를 알리는 기능(예: 잠자기 방지 켜짐)이 있으면 그 아이콘을, 없으면 기본 아이콘을 쓴다.
    private func updateStatusIcon() {
        let symbol = features.lazy.compactMap(\.statusSymbol).first ?? Self.defaultSymbol
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Islet")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    @objc func openSettings() {
        settingsWindow.show()
    }

    func showSettings(page: String?, appPath: String? = nil) {
        if let appPath { apps.model.select(path: appPath) }
        settingsWindow.show(page: appPath != nil ? apps.id : page)
    }

    private func renderSnapshots(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let router = SettingsRouter()
        for page in ["general", "apps", "window", "keepAwake"] {
            router.selection = page
            if page == "apps" { apps.model.select(path: "/System/Applications/Calculator.app") }
            Snapshot.render(SettingsRootView(features: features, router: router), size: CGSize(width: 880, height: 600),
                            name: "settings-\(page)", to: dir)
        }
    }

    /// 권한 → 그 권한이 필요한 기능 이름 (+ 선택적으로 쓰는 곳).
    static func permissionUsage(_ features: [IsletFeature]) -> [Permission: [String]] {
        var usage: [Permission: [String]] = [:]
        for feature in features {
            for permission in feature.requiredPermissions { usage[permission, default: []].append(feature.title) }
        }
        usage[.screenRecording, default: []].append("앱 스위처 창 미리보기 (선택)")
        return usage
    }
}

extension AppDelegate: NSMenuDelegate {
    /// 메뉴를 열 때마다 다시 구성한다 (기능별 항목의 상태가 바뀌므로).
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for feature in features where feature.isImplemented {
            let items = feature.makeMenuItems()
            guard !items.isEmpty else { continue }
            items.forEach(menu.addItem)
            menu.addItem(.separator())
        }
        let settings = NSMenuItem(title: "설정…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Islet 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }
}
