import ApplicationServices

/// AX 요소 → CGWindowID. 비공개지만 Rectangle·AltTab·Hammerspoon 등이 오래 써 온 안정적인 함수.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

public enum AXWindow {
    public static func windowID(of element: AXUIElement) -> CGWindowID? {
        var wid: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &wid) == .success, wid != 0 else { return nil }
        return wid
    }
}
