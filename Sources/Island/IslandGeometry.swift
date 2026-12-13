import CoreGraphics
import IsletCore

/// 노치 없는 화면에서 아일랜드를 둘 위치.
public enum IslandPlacement: String, Codable, CaseIterable, Sendable {
    /// 메뉴바 바로 아래에 떠 있는 알약.
    case belowMenuBar
    /// 메뉴바 가운데에 겹쳐서 (노치처럼 화면 맨 위에 붙음).
    case overMenuBar

    public var title: String {
        switch self {
        case .belowMenuBar: "메뉴바 아래"
        case .overMenuBar: "화면 맨 위에 노치처럼 (메뉴바에 겹침)"
        }
    }
}

/// 화면 하나에 대한 아일랜드 배치 계산 (순수 값 — 단위 테스트 대상).
/// 좌표는 NSScreen 과 같은 Cocoa 좌표(좌하단 원점).
public struct IslandGeometry: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case collapsed(hasActivity: Bool)
        /// 이벤트·알림: 높이는 접힌 상태 그대로, 노치 왼쪽으로 `left`, 오른쪽으로 `right` 만큼 넓어진다
        /// (각자 내용 크기대로 — 비대칭).
        case notification(left: CGFloat, right: CGFloat)
        /// 다른 앱 알림 카드: 노치(윗줄)에서 아래로 펼쳐지는 넓은 카드. 폭은 화면에 맞춰 정하고(`noticeCardWidth`), 높이는 내용대로.
        case card(height: CGFloat)
        case expanded

        /// 잠깐 보이는 이벤트 표시(날개 또는 알림 카드)인지.
        public var isNotification: Bool {
            switch self {
            case .notification, .card: true
            default: false
            }
        }

        public var isCard: Bool {
            if case .card = self { return true }
            return false
        }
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
    /// 펼친 상태: 노치를 감싸는 넓은 윗줄(탭·상태) 아래의 얕은 본문 영역.
    static let expandedSize = CGSize(width: 580, height: 118)
    /// 왼쪽 날개(아이콘 + 보낸 이/라벨) 폭 범위.
    public static let leftWingRange: ClosedRange<CGFloat> = 30...170
    /// 오른쪽 날개(본문/값) 폭 범위. 넘치면 오른쪽 본문만 말줄임.
    public static let rightWingRange: ClosedRange<CGFloat> = 40...260

    /// 날개 안쪽(노치 쪽) 여백과 바깥쪽 여백(+ 위쪽 곡선)을 더한 폭.
    public static func leftWing(forContentWidth width: CGFloat) -> CGFloat {
        clamp((width + 10 + topFlare + 8).rounded(.up), leftWingRange)
    }

    public static func rightWing(forContentWidth width: CGFloat) -> CGFloat {
        clamp((width + 10 + topFlare + 10).rounded(.up), rightWingRange)
    }

    static func clamp(_ v: CGFloat, _ r: ClosedRange<CGFloat>) -> CGFloat { min(max(v, r.lowerBound), r.upperBound) }

    /// 모양이 노치(화면 가운데) 기준으로 가로로 치우친 정도 (오른쪽 +).
    /// 알림 날개는 좌우 내용 폭대로, 상시 표시(접힌 채 활동 있음)는 왼쪽 날개만 있어 왼쪽으로 치우친다.
    public func horizontalOffset(for mode: Mode) -> CGFloat {
        guard attachedToTop else { return 0 }
        switch mode {
        case .notification(let l, let r):
            return (Self.clamp(r, Self.rightWingRange) - Self.clamp(l, Self.leftWingRange)) / 2
        case .collapsed(true):
            return -activityWing / 2
        default:
            return 0
        }
    }
    /// 펼친 패널 둘레의 동그란 화면 버튼: 지름, 패널과의 간격, 버튼 사이 간격.
    public static let ringButtonSize: CGFloat = 28
    public static let ringGap: CGFloat = 7
    public static let ringSpacing: CGFloat = 7
    /// 버튼이 차지하는 띠 두께 (창 크기·마우스 판정에 더한다).
    public static var ringBand: CGFloat { ringButtonSize + ringGap + 3 }

    /// 펼친 상태에서 마우스로 다룰 영역: 패널 + 버튼이 놓인 둘레.
    public func interactiveFrame(for mode: Mode, placement: IslandButtonPlacement) -> CGRect {
        let frame = frame(for: mode)
        guard mode == .expanded else { return frame }
        switch placement {
        case .bottom: return CGRect(x: frame.minX, y: frame.minY - Self.ringBand, width: frame.width, height: frame.height + Self.ringBand)
        // 양옆 버튼 줄은 윗줄 높이의 절반만큼 아래로 내려 놓여, 버튼이 많으면 맨 아래 버튼이 패널 아래로 조금 나온다.
        case .sides: return CGRect(x: frame.minX - Self.ringBand, y: frame.minY - Self.ringBand / 2,
                                   width: frame.width + Self.ringBand * 2, height: frame.height + Self.ringBand / 2)
        }
    }

    /// 알림 카드 폭 범위와 화면 폭에 대한 비율. 노치 양옆에 앱 이름·시간이 들어갈 자리는 늘 남긴다.
    public static let noticeCardWidthRange: ClosedRange<CGFloat> = 380...520
    public static let noticeCardScreenFraction: CGFloat = 0.3
    /// 알림 카드가 화면 가장자리와 띄울 최소 간격.
    public static let noticeCardScreenMargin: CGFloat = 16

    /// 알림 카드 폭: 화면 폭의 30% 를 380~520pt 로 자르고, 노치 양옆에 140pt 씩은 남기며, 좁은 화면에서는 화면 안에 들어가게.
    public var noticeCardWidth: CGFloat {
        let base = Self.clamp((screenFrame.width * Self.noticeCardScreenFraction).rounded(), Self.noticeCardWidthRange)
        let aroundNotch = attachedToTop ? (notch?.width ?? Self.virtualNotchWidth) + 280 : 0
        return min(max(base, aroundNotch), screenFrame.width - Self.noticeCardScreenMargin * 2).rounded()
    }

    /// 노치 없는 화면에 그리는 "가상 노치"의 너비 (MacBook 노치와 비슷하게).
    public static let virtualNotchWidth: CGFloat = 190
    /// 노치 아래 모서리 바깥으로 살짝 퍼지는 곡선(진짜 노치의 위쪽 모서리 모양) 폭.
    public static let topFlare: CGFloat = 6

    /// 상시 표시(재생 중·보관 중·안 읽은 알림)의 왼쪽 날개 안쪽 여백: 바깥(곡선 포함)과 노치 쪽.
    public static let activityOuterPadding: CGFloat = topFlare + 6
    public static let activityInnerPadding: CGFloat = 4
    /// 왼쪽 날개에서 앨범 아트(또는 종·보관함)와 파형·개수 배지 사이 간격, 배지 자리 폭 (두 자리 수까지).
    public static let activitySpacing: CGFloat = 5
    public static let activityBadgeSlot: CGFloat = 22

    /// 상시 표시 왼쪽 날개의 앨범 아트 크기.
    public var activityIconSize: CGFloat { max(14, collapsedHeight - 12) }

    /// 상시 표시(재생 중·보관 중·안 읽은 알림)일 때 노치 **왼쪽으로만** 넓어지는 폭.
    /// 오른쪽은 노치(또는 가상 노치) 폭을 넘지 않아 노치 바로 오른쪽 메뉴바 아이콘을 가리지 않는다.
    /// 앨범 아트(또는 종·보관함) 하나와 파형·개수 배지 하나가 나란히 들어간다.
    public var activityWing: CGFloat {
        (Self.activityOuterPadding + activityIconSize + Self.activitySpacing + Self.activityBadgeSlot + Self.activityInnerPadding).rounded(.up)
    }

    /// 접힌 상태의 높이: 노치 화면은 노치 높이, 메뉴바 겹침은 메뉴바 높이.
    public var collapsedHeight: CGFloat {
        if let notch { return notch.height }
        if placement == .overMenuBar { return menuBarHeight > 0 ? menuBarHeight : 24 }
        return 28
    }

    public func size(for mode: Mode) -> CGSize {
        switch mode {
        case .collapsed(let hasActivity):
            if attachedToTop {
                // 노치(또는 가상 노치)에 딱 맞추고, 활동이 있을 때만 왼쪽으로 넓힌다 (오른쪽은 노치 폭 그대로).
                let base = notch?.width ?? Self.virtualNotchWidth
                return CGSize(width: base + (hasActivity ? activityWing : 0), height: collapsedHeight)
            }
            return CGSize(width: hasActivity ? 150 : 110, height: collapsedHeight)
        case .notification(let l, let r):
            let lw = Self.clamp(l, Self.leftWingRange), rw = Self.clamp(r, Self.rightWingRange)
            if attachedToTop {
                return CGSize(width: (notch?.width ?? Self.virtualNotchWidth) + lw + rw, height: collapsedHeight)
            }
            // 메뉴바 아래 알약: 가운데 노치 자리가 없으니 두 날개만.
            return CGSize(width: lw + rw, height: collapsedHeight)
        case .card(let height):
            return CGSize(width: noticeCardWidth, height: max(height, collapsedHeight))
        case .expanded:
            // 윗줄(접힌 높이) + 본문. 노치 화면에선 윗줄이 노치 양옆 날개가 된다.
            return CGSize(width: Self.expandedSize.width, height: Self.expandedSize.height + collapsedHeight)
        }
    }

    /// 아일랜드 위쪽 가장자리의 y.
    public var topY: CGFloat {
        if attachedToTop { return screenFrame.maxY }
        return screenFrame.maxY - menuBarHeight - Self.gap
    }

    public func frame(for mode: Mode) -> CGRect {
        let size = size(for: mode)
        return CGRect(x: (screenFrame.midX - size.width / 2 + horizontalOffset(for: mode)).rounded(), y: topY - size.height,
                      width: size.width, height: size.height)
    }
}
