import AppKit
import ApplicationServices
import IsletCore

/// AXUIElement 로 창의 위치·크기를 바꾼다. 손쉬운 사용 권한이 필요하다.
@MainActor
enum WindowManager {
    private static var restoreMemory = RestoreMemory()

    /// 맨 앞 앱의 포커스 창에 동작 적용 (단축키·메뉴).
    static func perform(_ action: WindowAction) {
        // 권한은 매번 실시간 확인(AXIsProcessTrusted). 없으면 시스템 안내는 처음 한 번만, 그 뒤로는 비프음만
        // (설정 창 '윈도우 정렬' 탭에 권한 배너가 있다).
        guard PermissionPromptThrottle.shared.ensure(.accessibility) else {
            NSSound.beep()
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              let window = focusedWindow(of: app.processIdentifier) else {
            NSSound.beep()
            return
        }
        apply(action, to: window, pid: app.processIdentifier)
    }

    /// 특정 창에 동작 적용 (드래그 스냅에서도 사용).
    static func apply(_ action: WindowAction, to window: AXUIElement, pid: pid_t) {
        guard let current = frame(of: window) else { NSSound.beep(); return }
        let wid = AXWindow.windowID(of: window)
        let app = AXUIElementCreateApplication(pid)

        if action == .restore {
            guard let wid, let original = restoreMemory.takeRestoreFrame(window: wid) else { NSSound.beep(); return }
            setFrame(original, of: app, window: window)
            return
        }

        guard let target = targetFrame(for: action, current: current) else { NSSound.beep(); return }
        if let wid { restoreMemory.recordArrangement(window: wid, current: current, arranged: target) }
        setFrame(target, of: app, window: window)
        if let wid, let actual = frame(of: window) { restoreMemory.updateArranged(window: wid, actual: actual) }
    }

    static func targetFrame(for action: WindowAction, current: CGRect) -> CGRect? {
        let screens = axVisibleFrames()
        guard let index = WindowLayout.screenIndex(for: current, screens: screens) else { return nil }
        switch action {
        case .nextDisplay, .previousDisplay:
            guard screens.count > 1 else { return nil }
            let other = action == .nextDisplay
                ? WindowLayout.nextScreenIndex(after: index, screens: screens)
                : WindowLayout.previousScreenIndex(before: index, screens: screens)
            return WindowLayout.moveToScreen(window: current, from: screens[index], to: screens[other])
        case .restore:
            return nil
        default:
            return WindowLayout.frame(for: action, window: current, screen: screens[index])
        }
    }

    // MARK: - 화면

    static var primaryScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// 모든 화면의 visibleFrame(메뉴바·Dock 제외)을 AX 좌표로.
    static func axVisibleFrames() -> [CGRect] {
        NSScreen.screens.map { WindowLayout.axRect(fromCocoa: $0.visibleFrame, primaryScreenHeight: primaryScreenHeight) }
    }

    /// NSEvent.mouseLocation(좌하단 원점) → AX 좌표.
    static func axPoint(fromCocoa p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: primaryScreenHeight - p.y)
    }

    static func cocoaRect(fromAX rect: CGRect) -> CGRect {
        // 변환은 자기 역함수다.
        WindowLayout.axRect(fromCocoa: rect, primaryScreenHeight: primaryScreenHeight)
    }

    // MARK: - AX

    static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success, let value {
            return (value as! AXUIElement)
        }
        // 일부 앱은 FocusedWindow 를 주지 않으므로 MainWindow 로 대체.
        if AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &value) == .success, let value {
            return (value as! AXUIElement)
        }
        return nil
    }

    /// 화면 좌표(AX)에 있는 창과 그 앱 pid.
    static func window(at point: CGPoint) -> (AXUIElement, pid_t)? {
        let systemWide = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success,
              let element else { return nil }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if (role as? String) == kAXWindowRole { return (element, pid) }
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        return ((window as! AXUIElement), pid)
    }

    static func frame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private static func setFrame(_ rect: CGRect, of app: AXUIElement, window: AXUIElement) {
        // AXEnhancedUserInterface 가 켜진 앱(VoiceOver 대응 앱 등)은 크기 변경이 애니메이션되며
        // 위치가 틀어지므로 잠시 끈다 (Rectangle 과 같은 방식).
        let enhanced = "AXEnhancedUserInterface" as CFString
        var enhancedValue: CFTypeRef?
        let wasEnhanced = AXUIElementCopyAttributeValue(app, enhanced, &enhancedValue) == .success
            && (enhancedValue as? Bool) == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse) }
        defer { if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) } }

        var size = rect.size
        var origin = rect.origin
        guard let sizeValue = AXValueCreate(.cgSize, &size),
              let posValue = AXValueCreate(.cgPoint, &origin) else { return }
        // 크기 → 위치 → 크기: 다른 화면으로 옮길 때 이전 화면 크기에 걸려 잘리는 문제를 피한다.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
    }
}
