import AppKit
import ApplicationServices

/// 선택한 창을 앞으로 가져온다.
@MainActor
enum WindowActivator {
    static func activate(_ item: SwitcherItem) {
        let app = item.app
        guard !app.isTerminated else { return }
        if app.isHidden { app.unhide() }

        if let window = item.axWindow {
            raise(window, pid: app.processIdentifier, unminimize: item.candidate.kind == .minimized)
            bringAppForward(app)
            return
        }

        // AX 요소가 없는 창(다른 Space 등): 앱을 활성화하면 시스템이 해당 Space 로 이동한다.
        // 이동한 뒤에는 AX 로 그 창을 찾을 수 있으므로 잠시 후 정확한 창을 올린다.
        bringAppForward(app)
        guard let windowID = item.candidate.windowID else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if let window = WindowEnumerator.axWindow(pid: app.processIdentifier, windowID: windowID) {
                raise(window, pid: app.processIdentifier, unminimize: false)
            }
        }
    }

    private static func raise(_ window: AXUIElement, pid: pid_t, unminimize: Bool) {
        if unminimize {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// 메뉴바 앱(비활성)에서도 확실히 앞으로 오도록 LaunchServices 경로로 활성화한다.
    /// (macOS 14 의 협조적 활성화 때문에 NSRunningApplication.activate 는 무시될 수 있다.)
    private static func bringAppForward(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            app.activate()
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
    }
}
