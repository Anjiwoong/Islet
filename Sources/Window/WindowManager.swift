import AppKit
import ApplicationServices
import IsletCore

/// AXUIElement 로 창의 위치·크기를 바꾼다. 손쉬운 사용 권한이 필요하다.
@MainActor
enum WindowManager {
    private static var restoreMemory = RestoreMemory()

    /// 맨 앞 앱의 포커스 창에 동작 적용 (단축키·메뉴).
    static func perform(_ action: WindowAction, repeatHalfToAdjacent: Bool = false) {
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
        apply(action, to: window, pid: app.processIdentifier, repeatHalfToAdjacent: repeatHalfToAdjacent)
    }

    /// 특정 창에 동작 적용 (드래그 스냅에서도 사용).
    static func apply(_ action: WindowAction, to window: AXUIElement, pid: pid_t, repeatHalfToAdjacent: Bool = false) {
        guard let current = frame(of: window) else { NSSound.beep(); return }
        let wid = AXWindow.windowID(of: window)
        let app = AXUIElementCreateApplication(pid)

        if action == .restore {
            guard let wid, let original = restoreMemory.takeRestoreFrame(window: wid) else { NSSound.beep(); return }
            setFrame(original, of: app, window: window)
            return
        }

        guard let target = targetFrame(for: action, current: current, repeatHalfToAdjacent: repeatHalfToAdjacent) else { NSSound.beep(); return }
        if let wid { restoreMemory.recordArrangement(window: wid, current: current, arranged: target) }
        setFrame(target, of: app, window: window)
        if let wid, let actual = frame(of: window) { restoreMemory.updateArranged(window: wid, actual: actual) }
    }

    static func targetFrame(for action: WindowAction, current: CGRect, repeatHalfToAdjacent: Bool = false) -> CGRect? {
        let physical = layoutScreens()
        let screens = physical.map { WindowLayout.axRect(fromCocoa: $0.visibleFrame, primaryScreenHeight: primaryScreenHeight) }
        if repeatHalfToAdjacent && (action == .leftHalf || action == .rightHalf) {
            let full = physical.map { WindowLayout.axRect(fromCocoa: $0.frame, primaryScreenHeight: primaryScreenHeight) }
            return WindowLayout.halfShortcutFrame(for: action, window: current, visibleFrames: screens, fullFrames: full)
        }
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
        layoutScreens().map { WindowLayout.axRect(fromCocoa: $0.visibleFrame, primaryScreenHeight: primaryScreenHeight) }
    }

    private static func layoutScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        let mirrored = screens.map { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayMirrorsDisplay(id.uint32Value) != kCGNullDirectDisplay
        }
        return WindowLayout.independentScreenIndices(frames: screens.map(\.frame), mirrored: mirrored).map { screens[$0] }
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
        // 그 자리의 일반 창 주인 앱을 먼저 찾고, 그 앱 요소에만 대기 시간을 걸어 묻는다.
        // (시스템 전체 요소에 대기 시간을 걸면 앱 안의 모든 접근성 호출 기본값이 바뀐다.)
        // 응답 없는 앱 위를 클릭해도 메인 스레드가 기본 대기 시간(수 초)만큼 멈추지 않는다.
        guard let owner = windowOwner(at: point) else { return nil }
        let app = AXUIElementCreateApplication(owner)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &element) == .success,
              let element else { return nil }
        var pid: pid_t = owner
        AXUIElementGetPid(element, &pid)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if (role as? String) == kAXWindowRole { return (element, pid) }
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        let windowElement = window as! AXUIElement
        AXUIElementSetMessagingTimeout(windowElement, messagingTimeout)
        return (windowElement, pid)
    }

    /// 화면 좌표(AX = CG 전역 좌표)에서 맨 앞에 있는 일반 레벨 창의 앱 pid (Islet 자신의 창은 제외).
    private static func windowOwner(at point: CGPoint) -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict), bounds.contains(point) else { continue }
            // 메뉴·패널(높은 레이어)과 Islet 자신의 창(아일랜드처럼 투명한 부분은 클릭이 통과)은 건너뛴다.
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID else { continue }
            return pid
        }
        return nil
    }

    /// 다른 앱에 보내는 접근성 호출의 최대 대기 시간 (초).
    static let messagingTimeout: Float = 0.2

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
        // 위치가 틀어지므로 크기·위치를 바꾸는 동안만 잠시 끈다.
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
