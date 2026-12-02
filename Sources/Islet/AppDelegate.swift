import AppKit
import IsletCore
import Launcher
import InputSource
import Window
import AppSwitcher
import Uninstaller
import KeepAwake
import Island

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 설정 창 사이드바 순서이기도 하다.
    let features: [IsletFeature] = [
        LauncherFeature(),
        InputSourceFeature(),
        WindowFeature(),
        AppSwitcherFeature(),
        UninstallerFeature(),
        KeepAwakeFeature(),
        IslandFeature(),
    ]

    private var statusItem: NSStatusItem!
    private lazy var settingsWindow = SettingsWindowController(features: features)

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        features.filter(\.isImplemented).forEach { $0.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        features.forEach { $0.stop() }
    }

    /// Finder 등에서 이미 실행 중인 Islet 을 다시 열면 설정 창을 보여 준다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "capsule.portrait.fill", accessibilityDescription: "Islet")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let settings = NSMenuItem(title: "설정…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Islet 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc func openSettings() {
        settingsWindow.show()
    }
}
