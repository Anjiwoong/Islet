import CoreGraphics

/// 창 프레임 계산 (순수 함수 — 단위 테스트 대상).
///
/// 모든 좌표는 Accessibility API 와 같은 "전역 좌상단 원점, y 아래로 증가" 좌표계다.
/// NSScreen(좌하단 원점)에서 변환할 때는 `axRect(fromCocoa:primaryScreenHeight:)` 를 쓴다.
public enum WindowLayout {
    public enum HorizontalDirection { case left, right }

    /// Full display bounds determine physical direction, independently of menu bars,
    /// docks, backing pixels and screen enumeration order. With exactly two independent
    /// vertically stacked screens, either direction goes to the other screen.
    public static func adjacentScreenIndex(from index: Int, direction: HorizontalDirection, screens: [CGRect]) -> Int? {
        guard screens.indices.contains(index) else { return nil }
        let source = screens[index]
        let candidates = screens.indices.filter { other in
            guard other != index, screens[other] != source else { return false }
            return direction == .right ? screens[other].minX >= source.maxX - 1
                : screens[other].maxX <= source.minX + 1
        }
        func rank(_ index: Int) -> (Int, CGFloat, CGFloat, CGFloat, Int) {
            let other = screens[index]
            let overlap = min(source.maxY, other.maxY) - max(source.minY, other.minY)
            let horizontal = direction == .right ? other.minX - source.maxX : source.minX - other.maxX
            return (overlap > 0 ? 0 : 1, max(0, horizontal), max(0, -overlap), abs(source.midY - other.midY), index)
        }
        if let directional = candidates.min(by: { rank($0) < rank($1) }) { return directional }
        let unique = independentScreenIndices(frames: screens, mirrored: Array(repeating: false, count: screens.count))
        guard unique.count == 2, let other = unique.first(where: { screens[$0] != source }) else { return nil }
        let destination = screens[other]
        let horizontalOverlap = min(source.maxX, destination.maxX) - max(source.minX, destination.minX)
        let stacked = destination.maxY <= source.minY + 1 || destination.minY >= source.maxY - 1
        return horizontalOverlap > 1 && stacked ? other : nil
    }

    /// Mirror destinations and duplicate logical bounds are one workspace, regardless of render scale.
    public static func independentScreenIndices(frames: [CGRect], mirrored: [Bool]) -> [Int] {
        guard frames.count == mirrored.count else { return [] }
        return frames.indices.reduce(into: [Int]()) { result, index in
            guard !mirrored[index], !result.contains(where: { frames[$0] == frames[index] }) else { return }
            result.append(index)
        }
    }

    /// The first shortcut snaps locally. A separate press on an already snapped half
    /// moves to that same half of the directional neighbor, without wrapping.
    public static func halfShortcutFrame(for action: WindowAction, window: CGRect,
                                         visibleFrames: [CGRect], fullFrames: [CGRect], tolerance: CGFloat = 2) -> CGRect? {
        guard action == .leftHalf || action == .rightHalf, visibleFrames.count == fullFrames.count,
              let index = screenIndex(for: window, screens: fullFrames) else { return nil }
        let local = frame(for: action, window: window, screen: visibleFrames[index])
        let snapped = abs(window.minX - local.minX) <= tolerance && abs(window.minY - local.minY) <= tolerance &&
            abs(window.width - local.width) <= tolerance && abs(window.height - local.height) <= tolerance
        guard snapped else { return local }
        guard let other = adjacentScreenIndex(from: index, direction: action == .rightHalf ? .right : .left, screens: fullFrames) else {
            return window
        }
        return frame(for: action, window: window, screen: visibleFrames[other])
    }

    /// 같은 화면 안에서의 목표 프레임. center 는 크기 유지, 비율 영역이 없는 동작(restore·디스플레이)은 현재 프레임.
    public static func frame(for action: WindowAction, window: CGRect, screen visible: CGRect) -> CGRect {
        if action == .center { return centered(window.size, in: visible) }
        guard let unit = action.unitRect else { return window }
        return frame(unit: unit, in: visible)
    }

    /// 비율 영역 → 실제 프레임. 경계를 각각 반올림해 이웃한 영역끼리 틈·겹침이 없게 한다.
    public static func frame(unit: CGRect, in visible: CGRect) -> CGRect {
        func x(_ f: CGFloat) -> CGFloat { (visible.minX + f * visible.width).rounded() }
        func y(_ f: CGFloat) -> CGFloat { (visible.minY + f * visible.height).rounded() }
        let x0 = x(unit.minX), x1 = unit.maxX >= 1 ? visible.maxX : x(unit.maxX)
        let y0 = y(unit.minY), y1 = unit.maxY >= 1 ? visible.maxY : y(unit.maxY)
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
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

    /// 이전 화면 인덱스 (nextScreenIndex 의 반대 방향).
    public static func previousScreenIndex(before index: Int, screens: [CGRect]) -> Int {
        let order = screens.indices.sorted {
            (screens[$0].minX, screens[$0].minY) < (screens[$1].minX, screens[$1].minY)
        }
        guard let pos = order.firstIndex(of: index) else { return index }
        return order[(pos - 1 + order.count) % order.count]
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
