import AppKit
import ApplicationServices

/// AXUIElement 로 앞 창의 위치·크기를 바꾼다. 손쉬운 사용 권한이 필요하다.
@MainActor
enum WindowManager {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// 권한이 없으면 시스템 권한 요청 대화상자를 띄운다 (처음 한 번만 뜸).
    @discardableResult
    static func requestTrust() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func perform(_ action: WindowAction) {
        guard isTrusted else {
            requestTrust()
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              let window = focusedWindow(of: app.processIdentifier),
              let current = frame(of: window) else {
            NSSound.beep()
            return
        }

        let screens = axVisibleFrames()
        guard let index = WindowLayout.screenIndex(for: current, screens: screens) else { return }

        let target: CGRect
        if action == .nextDisplay {
            guard screens.count > 1 else { NSSound.beep(); return }
            let next = WindowLayout.nextScreenIndex(after: index, screens: screens)
            target = WindowLayout.moveToScreen(window: current, from: screens[index], to: screens[next])
        } else {
            target = WindowLayout.frame(for: action, window: current, screen: screens[index])
        }
        setFrame(target, of: AXUIElementCreateApplication(app.processIdentifier), window: window)
    }

    // MARK: - 화면

    /// 모든 화면의 visibleFrame(메뉴바·Dock 제외)을 AX 좌표로.
    static func axVisibleFrames() -> [CGRect] {
        guard let primary = NSScreen.screens.first else { return [] }
        return NSScreen.screens.map {
            WindowLayout.axRect(fromCocoa: $0.visibleFrame, primaryScreenHeight: primary.frame.height)
        }
    }

    // MARK: - AX

    private static func focusedWindow(of pid: pid_t) -> AXUIElement? {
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

    private static func frame(of window: AXUIElement) -> CGRect? {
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
