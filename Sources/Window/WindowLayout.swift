import CoreGraphics

/// 창 프레임 계산 (순수 함수 — 단위 테스트 대상).
///
/// 모든 좌표는 Accessibility API 와 같은 "전역 좌상단 원점, y 아래로 증가" 좌표계다.
/// NSScreen(좌하단 원점)에서 변환할 때는 `axRect(fromCocoa:primaryScreenHeight:)` 를 쓴다.
public enum WindowLayout {
    /// 같은 화면 안에서의 목표 프레임. `nextDisplay` 는 `moveToScreen` 을 쓴다.
    public static func frame(for action: WindowAction, window: CGRect, screen visible: CGRect) -> CGRect {
        let halfW = (visible.width / 2).rounded(.down)
        let halfH = (visible.height / 2).rounded(.down)
        switch action {
        case .leftHalf:
            return CGRect(x: visible.minX, y: visible.minY, width: halfW, height: visible.height)
        case .rightHalf:
            return CGRect(x: visible.maxX - halfW, y: visible.minY, width: halfW, height: visible.height)
        case .topHalf:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: halfH)
        case .bottomHalf:
            return CGRect(x: visible.minX, y: visible.maxY - halfH, width: visible.width, height: halfH)
        case .maximize:
            return visible
        case .center:
            return centered(window.size, in: visible)
        case .nextDisplay:
            return window
        }
    }

    /// 크기를 유지한 채(화면보다 크면 줄여서) 가운데로.
    public static func centered(_ size: CGSize, in visible: CGRect) -> CGRect {
        let w = min(size.width, visible.width)
        let h = min(size.height, visible.height)
        return CGRect(x: (visible.midX - w / 2).rounded(), y: (visible.midY - h / 2).rounded(), width: w, height: h)
    }

    /// 다른 화면으로 옮길 때: 원래 화면에서의 상대 위치·비율을 유지한다.
    public static func moveToScreen(window: CGRect, from source: CGRect, to target: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0 else { return centered(window.size, in: target) }
        let rx = (window.minX - source.minX) / source.width
        let ry = (window.minY - source.minY) / source.height
        let rw = window.width / source.width
        let rh = window.height / source.height
        var rect = CGRect(x: target.minX + rx * target.width,
                          y: target.minY + ry * target.height,
                          width: min(rw * target.width, target.width),
                          height: min(rh * target.height, target.height))
        // 화면 밖으로 삐져나가지 않게 안쪽으로 밀어 넣는다.
        rect.origin.x = min(max(rect.minX, target.minX), target.maxX - rect.width)
        rect.origin.y = min(max(rect.minY, target.minY), target.maxY - rect.height)
        return rect.integral
    }

    /// 창과 가장 많이 겹치는 화면의 인덱스 (겹치지 않으면 창 중심에 가장 가까운 화면).
    public static func screenIndex(for window: CGRect, screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let areas = screens.map { s -> CGFloat in
            let i = s.intersection(window)
            return i.isNull ? 0 : i.width * i.height
        }
        if let best = areas.indices.max(by: { areas[$0] < areas[$1] }), areas[best] > 0 { return best }
        let c = CGPoint(x: window.midX, y: window.midY)
        return screens.indices.min { distance(c, screens[$0]) < distance(c, screens[$1]) }
    }

    /// 다음 화면 인덱스: 왼쪽→오른쪽(같으면 위→아래) 순서로 순환.
    public static func nextScreenIndex(after index: Int, screens: [CGRect]) -> Int {
        let order = screens.indices.sorted {
            (screens[$0].minX, screens[$0].minY) < (screens[$1].minX, screens[$1].minY)
        }
        guard let pos = order.firstIndex(of: index) else { return index }
        return order[(pos + 1) % order.count]
    }

    /// NSScreen 좌표(좌하단 원점) → AX 좌표(좌상단 원점). 기준은 주 화면(NSScreen.screens[0]) 높이.
    public static func axRect(fromCocoa rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }
}
