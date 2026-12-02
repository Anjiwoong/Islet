import CoreGraphics

/// 창을 화면 가장자리·모서리로 끌 때의 스냅 영역 (Magnet 방식).
///
/// Magnet 문서 기준:
/// - 모서리 → 사분면, 왼쪽/오른쪽 가장자리 → 절반, 위쪽 가장자리 → 최대화
/// - 아래쪽 가장자리 → 3분할, 아래 가장자리를 따라 옆 칸으로 밀면 2/3 로 확장
/// - 세로 모니터: 좌우 가장자리 → 세로 3분할, 아래 가장자리 → 아래쪽 절반
public struct SnapZones: Sendable {
    /// 가장자리로 인정하는 거리(pt).
    public var edgeThreshold: CGFloat = 6
    /// 모서리로 인정하는 크기(pt).
    public var cornerSize: CGFloat = 40

    public init() {}

    /// - Parameters:
    ///   - point: 마우스 위치 (AX 좌표: 좌상단 원점).
    ///   - screen: 마우스가 있는 화면의 전체 프레임 (AX 좌표, 메뉴바 포함).
    ///   - bottomSlideStart: 아래 가장자리에 처음 닿았을 때의 3분할 칸 (0,1,2). 2/3 확장 판단용.
    public func action(at point: CGPoint, screen: CGRect, bottomSlideStart: Int? = nil) -> WindowAction? {
        guard screen.insetBy(dx: -1, dy: -1).contains(point) else { return nil }
        let left = point.x - screen.minX <= edgeThreshold
        let right = screen.maxX - point.x <= edgeThreshold + 1
        let top = point.y - screen.minY <= edgeThreshold
        let bottom = screen.maxY - point.y <= edgeThreshold + 1
        let nearLeft = point.x - screen.minX <= cornerSize
        let nearRight = screen.maxX - point.x <= cornerSize
        let nearTop = point.y - screen.minY <= cornerSize
        let nearBottom = screen.maxY - point.y <= cornerSize

        // 모서리 → 사분면
        if (left && nearTop) || (top && nearLeft) { return .topLeftQuarter }
        if (right && nearTop) || (top && nearRight) { return .topRightQuarter }
        if (left && nearBottom) || (bottom && nearLeft) { return .bottomLeftQuarter }
        if (right && nearBottom) || (bottom && nearRight) { return .bottomRightQuarter }

        let isPortrait = screen.height > screen.width
        if isPortrait {
            if left || right {
                switch thirdIndex(point.y - screen.minY, of: screen.height) {
                case 0: return .topThird
                case 1: return .middleThird
                default: return .bottomThird
                }
            }
            if top { return .maximize }
            if bottom { return .bottomHalf }
            return nil
        }

        if left { return .leftHalf }
        if right { return .rightHalf }
        if top { return .maximize }
        if bottom {
            let current = thirdIndex(point.x - screen.minX, of: screen.width)
            if let start = bottomSlideStart, start != current {
                // 옆 칸으로 밀면 두 칸을 합친 2/3.
                switch (min(start, current), max(start, current)) {
                case (0, 1): return .leftTwoThirds
                case (1, 2): return .rightTwoThirds
                default: break
                }
            }
            return [.leftThird, .centerThird, .rightThird][current]
        }
        return nil
    }

    /// 0, 1, 2 중 어느 3분할 칸인지.
    public func thirdIndex(_ offset: CGFloat, of length: CGFloat) -> Int {
        guard length > 0 else { return 0 }
        return min(2, max(0, Int(offset / (length / 3))))
    }
}
