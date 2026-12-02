import CoreGraphics

/// 노치 없는 화면에서 아일랜드를 둘 위치.
public enum IslandPlacement: String, Codable, CaseIterable, Sendable {
    /// 메뉴바 바로 아래에 떠 있는 알약.
    case belowMenuBar
    /// 메뉴바 가운데에 겹쳐서 (노치처럼 화면 맨 위에 붙음).
    case overMenuBar

    public var title: String {
        switch self {
        case .belowMenuBar: "메뉴바 아래"
        case .overMenuBar: "메뉴바 위에 겹쳐서"
        }
    }
}

/// 화면 하나에 대한 아일랜드 배치 계산 (순수 값 — 단위 테스트 대상).
/// 좌표는 NSScreen 과 같은 Cocoa 좌표(좌하단 원점).
public struct IslandGeometry: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case collapsed(hasActivity: Bool)
        case notification
        case expanded
    }

    public var screenFrame: CGRect
    /// 노치 너비·높이 (노치가 없으면 nil).
    public var notch: CGSize?
    /// 메뉴바 높이 (메뉴바 자동 숨김이면 0).
    public var menuBarHeight: CGFloat
    public var placement: IslandPlacement

    public init(screenFrame: CGRect, notch: CGSize?, menuBarHeight: CGFloat, placement: IslandPlacement) {
        self.screenFrame = screenFrame
        self.notch = notch
        self.menuBarHeight = menuBarHeight
        self.placement = placement
    }

    /// 화면 맨 위에 붙는 모양인지 (노치 화면, 또는 메뉴바 위 배치). 위쪽 모서리를 각지게 그린다.
    public var attachedToTop: Bool { notch != nil || placement == .overMenuBar }

    static let gap: CGFloat = 6
    static let expandedSize = CGSize(width: 420, height: 150)
    static let notificationWidth: CGFloat = 340
    /// 노치 양옆에 활동(앨범 아트·재생 표시)을 보여 줄 폭.
    static let activityWing: CGFloat = 36

    /// 접힌 상태의 높이.
    public var collapsedHeight: CGFloat {
        if let notch { return notch.height }
        if placement == .overMenuBar { return max(22, menuBarHeight > 0 ? menuBarHeight - 2 : 24) }
        return 28
    }

    public func size(for mode: Mode) -> CGSize {
        switch mode {
        case .collapsed(let hasActivity):
            if let notch { return CGSize(width: notch.width + (hasActivity ? Self.activityWing * 2 : 0), height: notch.height) }
            return CGSize(width: hasActivity ? 150 : 110, height: collapsedHeight)
        case .notification:
            let extra: CGFloat = attachedToTop ? collapsedHeight : 0
            return CGSize(width: max(Self.notificationWidth, (notch?.width ?? 0) + 120), height: 44 + extra)
        case .expanded:
            let extra: CGFloat = attachedToTop ? collapsedHeight : 0
            return CGSize(width: Self.expandedSize.width, height: Self.expandedSize.height + extra)
        }
    }

    /// 아일랜드 위쪽 가장자리의 y.
    public var topY: CGFloat {
        if attachedToTop { return screenFrame.maxY }
        return screenFrame.maxY - menuBarHeight - Self.gap
    }

    public func frame(for mode: Mode) -> CGRect {
        let size = size(for: mode)
        return CGRect(x: (screenFrame.midX - size.width / 2).rounded(), y: topY - size.height,
                      width: size.width, height: size.height)
    }
}
