import CoreGraphics

// MARK: - 규칙 (순수 — 테스트 대상)

public enum MenuBarOrganizerRules {
    /// 예전 방식의 고정 길이. macOS 26 이후에는 메뉴바보다 긴 아이템은 그 아이템만 숨겨지고 나머지는 그대로라 쓰지 않는다.
    public static let collapsedLength: CGFloat = 10_000

    /// 숨길 때 구분선 길이: 구분선 오른쪽 끝에서 왼쪽 한계(앞 앱 메뉴의 오른쪽 끝, 노치 화면은 노치 오른쪽)까지 딱 채운다.
    /// 그러면 구분선 왼쪽 아이콘은 들어갈 자리가 없어 메뉴바에서 빠진다 (구분선 자신은 남아 다시 펼칠 수 있다).
    public static func fittedLength(separatorMaxX: CGFloat, leftLimit: CGFloat, margin: CGFloat = 6) -> CGFloat {
        max(separatorLength, (separatorMaxX - leftLimit - margin).rounded(.down))
    }

    /// 왼쪽 한계: 화면 왼쪽 끝, 앞 앱 메뉴 오른쪽 끝, 노치 오른쪽 끝 중 가장 오른쪽.
    public static func leftLimit(screenMinX: CGFloat, appMenusMaxX: CGFloat?, notchMaxX: CGFloat?) -> CGFloat {
        max(screenMinX, appMenusMaxX ?? screenMinX, notchMaxX ?? screenMinX)
    }
    public static let separatorLength: CGFloat = 12

    /// 숨겨도 되는지: 구분선이 화살표 왼쪽에 있어야 한다 (아니면 화살표까지 밀려나 다시 펼칠 수 없다).
    public static func canCollapse(separatorMinX: CGFloat?, toggleMinX: CGFloat?) -> Bool {
        guard let separatorMinX, let toggleMinX else { return false }
        return separatorMinX < toggleMinX
    }

    /// 아이콘이 구분선 왼쪽(숨김 영역)인지. 메뉴바 아이콘은 오른쪽에서 왼쪽으로 쌓인다.
    public static func isHidden(iconMidX: CGFloat, separatorMinX: CGFloat) -> Bool { iconMidX < separatorMinX }

    /// 메뉴바 아이콘 목록에서 이 항목이 메뉴바 정리의 구분선 자신인지 (위치·폭이 같으면).
    public static func isSeparator(_ frame: CGRect, separator: CGRect) -> Bool {
        abs(frame.minX - separator.minX) < 2 && abs(frame.width - separator.width) < 2
    }

    /// 노치 오른쪽에 들어갈 수 있는 폭보다 아이콘이 많으면 몇 pt 넘치는지 (0 = 다 들어감).
    public static func overflow(iconWidths: [CGFloat], spacing: CGFloat = 4, available: CGFloat) -> CGFloat {
        let total = iconWidths.reduce(0, +) + spacing * CGFloat(max(0, iconWidths.count - 1))
        return max(0, total - available)
    }
}
