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

    /// 노치 오른쪽에 들어갈 수 있는 폭보다 아이콘이 많으면 몇 pt 넘치는지 (0 = 다 들어감).
    public static func overflow(iconWidths: [CGFloat], spacing: CGFloat = 4, available: CGFloat) -> CGFloat {
        let total = iconWidths.reduce(0, +) + spacing * CGFloat(max(0, iconWidths.count - 1))
        return max(0, total - available)
    }
}

// MARK: - 노치·아일랜드에 가려지는 구간 (순수 — 테스트 대상)

/// 화면 하나의 메뉴바에서 아이콘이 노치나 아일랜드에 가려지는 곳.
///
/// 메뉴바 아이콘은 오른쪽 끝에서 왼쪽으로 쌓이므로, 오른쪽 묶음이 어디까지 가려지지 않고 보이는지가 중요하다.
/// - 노치 화면: 노치 왼쪽으로는 아이콘이 아예 놓이지 않고(시스템이 숨김), 아일랜드가 상시 날개를 펴면
///   노치 오른쪽 끝에서 날개 폭만큼이 더 가려진다.
/// - 노치 없는 화면: 아일랜드를 메뉴바에 겹쳐 두면 가운데(가상 노치 + 날개)만 가려지고 그 왼쪽은 다시 보인다.
///   메뉴바 아래 알약이면 가려지는 곳이 없다.
public struct MenuBarIconArea: Equatable, Sendable {
    public enum Coverage: Equatable, Sendable {
        /// 가려지지 않음.
        case clear
        /// 노치(또는 메뉴바에 겹친 아일랜드)에 늘 가려짐.
        case always
        /// 아일랜드가 상시 날개(재생 중 등)를 펴는 동안만 가려짐.
        case whileWings
    }

    public var screenMinX: CGFloat
    public var screenMaxX: CGFloat
    /// 노치 오른쪽 끝 (노치가 없으면 nil).
    public var notchMaxX: CGFloat?
    /// 아일랜드가 메뉴바에서 차지하는 범위 (아일랜드를 띄우지 않았거나 메뉴바 아래 알약이면 nil).
    public var island: IslandMenuBarFootprint?

    public init(screenMinX: CGFloat, screenMaxX: CGFloat, notchMaxX: CGFloat?, island: IslandMenuBarFootprint?) {
        self.screenMinX = screenMinX
        self.screenMaxX = screenMaxX
        self.notchMaxX = notchMaxX
        self.island = island
    }

    /// 경계에 걸친 아이콘을 가렸다고 볼 최소 겹침 (반올림 오차·날개 바깥 곡선 몫).
    public static let tolerance: CGFloat = 2

    /// 가려지는 구간: 날개를 폈을 때(`wings`) 또는 접었을 때. 노치 화면은 화면 왼쪽 끝부터 이어진다.
    public func blockedSpan(wings: Bool) -> ClosedRange<CGFloat>? {
        let islandSpan = island.map { wings ? $0.withWings : $0.resting }
        if let notchMaxX {
            return screenMinX...max(notchMaxX, islandSpan?.upperBound ?? notchMaxX)
        }
        return islandSpan
    }

    /// 오른쪽 아이콘 묶음이 가려지지 않고 들어갈 수 있는 왼쪽 경계.
    /// 가려지는 곳이 없으면 화면 왼쪽 끝 (앞 앱 메뉴는 따로 본다).
    public func rightGroupMinX(wings: Bool) -> CGFloat {
        blockedSpan(wings: wings).map { max(screenMinX, $0.upperBound) } ?? screenMinX
    }

    /// 상시 날개 때문에 오른쪽 묶음이 더 좁아지는 폭 (날개를 접었을 때 대비).
    public var rightWingLoss: CGFloat { rightGroupMinX(wings: true) - rightGroupMinX(wings: false) }

    /// 오른쪽 묶음 아이콘 폭으로 어림한, 늘(날개 없이도) 가려지는 폭. 시계·제어 센터 몫(`reserve`)은 빼고 본다.
    /// 노치 화면은 넘친 만큼 전부 가려지고, 노치 없는 화면은 메뉴바에 겹친 아일랜드 폭까지만 가려진다(그 왼쪽은 다시 보임).
    public func alwaysCoveredWidth(iconWidths: [CGFloat], reserve: CGFloat = 120) -> CGFloat {
        guard let span = blockedSpan(wings: false) else { return 0 }
        let over = MenuBarOrganizerRules.overflow(iconWidths: iconWidths, available: screenMaxX - reserve - span.upperBound)
        return notchMaxX != nil ? over : min(over, span.upperBound - span.lowerBound)
    }

    /// 지금 놓인 아이콘(전역 x 범위들) 중 상시 날개를 펴는 동안에만 가려지는 수.
    public func wingCoveredCount(_ spans: [ClosedRange<CGFloat>]) -> Int {
        spans.filter { coverage(minX: $0.lowerBound, maxX: $0.upperBound) == .whileWings }.count
    }

    /// 아이콘 하나(전역 x 범위)가 가려지는지.
    public func coverage(minX: CGFloat, maxX: CGFloat) -> Coverage {
        func overlaps(_ span: ClosedRange<CGFloat>?) -> Bool {
            guard let span else { return false }
            return min(maxX, span.upperBound) - max(minX, span.lowerBound) >= Self.tolerance
        }
        if overlaps(blockedSpan(wings: false)) { return .always }
        if overlaps(blockedSpan(wings: true)) { return .whileWings }
        return .clear
    }
}

extension MenuBarOrganizerRules {
    /// 노치가 늘 가리는 아이콘 수의 어림 (넘친 폭을 아이콘 하나 30pt 로 나눠 올림).
    public static func estimatedIconCount(overflow: CGFloat, iconWidth: CGFloat = 30) -> Int {
        overflow > 0 ? Int((overflow / iconWidth).rounded(.up)) : 0
    }

    /// 설정 페이지의 노치·아일랜드 안내. 둘 다 0 이면 nil.
    /// - Parameters:
    ///   - notchCount: 노치(또는 메뉴바에 겹친 아일랜드)에 늘 가려지는 아이콘 수.
    ///   - wingCount: 재생 중 상시 날개를 펴면 더 가려지는 아이콘 수.
    ///   - wingsShown: 지금 날개를 펴 두었는지.
    ///   - hasNotch: 노치 화면인지 (아니면 메뉴바에 겹친 아일랜드가 가린다).
    public static func coverageNote(notchCount: Int, wingCount: Int, wingsShown: Bool, hasNotch: Bool = true) -> String? {
        var lines: [String] = []
        if notchCount > 0 {
            lines.append(hasNotch ? "아이콘 약 \(notchCount)개가 노치에 가려질 수 있습니다."
                                  : "아이콘 약 \(notchCount)개가 메뉴바 가운데 아일랜드에 가려질 수 있습니다.")
        }
        if wingCount > 0 {
            let wing = hasNotch ? "노치 옆 아일랜드 날개" : "아일랜드 날개"
            lines.append(wingsShown
                         ? "지금 \(wing)에 아이콘 \(wingCount)개가 가려져 있습니다."
                         : "노래가 재생되는 동안에는 \(wing)에 아이콘 \(wingCount)개가 더 가려질 수 있습니다.")
        }
        guard !lines.isEmpty else { return nil }
        lines.append("덜 쓰는 아이콘을 구분선 왼쪽으로 옮겨 보세요.")
        return lines.joined(separator: " ")
    }
}
