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

    // MARK: - 스위처 안 정리 (W·M·Q·H)

    /// 고른 항목에 정리 동작을 한다. 할 수 없으면 false.
    static func perform(_ operation: SwitcherOperation, on item: SwitcherItem) -> Bool {
        let app = item.app
        guard !app.isTerminated else { return false }
        switch operation {
        case .closeWindow:
            // 닫기 단추를 누른다: 저장하지 않은 문서가 있으면 앱이 확인 창을 띄운다.
            guard let window = item.axWindow, let button = element(window, kAXCloseButtonAttribute) else { return false }
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        case .minimize:
            guard let window = item.axWindow else { return false }
            let minimize = item.candidate.kind != .minimized
            return AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString,
                                                (minimize ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef) == .success
        case .quitApp:
            // 일반 종료 요청 (저장 확인은 앱이 한다).
            return app.terminate()
        case .hideApp:
            return app.isHidden ? app.unhide() : app.hide()
        }
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(element, 0.3)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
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
