import ApplicationServices

/// AX 요소 → CGWindowID. 비공개 함수지만 여러 macOS 버전에 걸쳐 바뀌지 않은 안정적인 함수.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

public enum AXWindow {
    public static func windowID(of element: AXUIElement) -> CGWindowID? {
        var wid: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &wid) == .success, wid != 0 else { return nil }
        return wid
    }
}
