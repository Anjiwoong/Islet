import AppKit
import Combine

/// 아일랜드가 화면 하나의 메뉴바 띠에서 차지하는 가로 범위 (순수 값). 좌표는 NSScreen 과 같은 전역 x.
///
/// 아일랜드(Island 모듈)가 채우고 메뉴바 정리(Islet 앱)가 읽는다. 두 모듈은 서로를 모르고 이 값만 주고받는다.
/// 메뉴바 아래에 떠 있는 알약 모양처럼 메뉴바에 겹치지 않으면 값을 두지 않는다.
public struct IslandMenuBarFootprint: Equatable, Sendable {
    /// 날개 없이 접힌 모양 (노치 화면은 노치, 노치 없는 화면은 메뉴바 가운데의 가상 노치).
    public var resting: ClosedRange<CGFloat>
    /// 재생 중·보관 중·안 읽은 알림처럼 오래 떠 있는 날개를 양옆으로 편 모양.
    public var withWings: ClosedRange<CGFloat>
    /// 지금 그 상시 날개를 펴 두었는지. 볼륨·곡 바뀜·알림 카드·펼침처럼 잠깐 뜨는 표시는 여기에 넣지 않는다.
    public var wingsShown: Bool

    public init(resting: ClosedRange<CGFloat>, withWings: ClosedRange<CGFloat>, wingsShown: Bool) {
        self.resting = resting
        self.withWings = withWings
        self.wingsShown = wingsShown
    }

    /// 지금 오래 떠 있는 모양이 차지하는 범위.
    public var current: ClosedRange<CGFloat> { wingsShown ? withWings : resting }
    /// 날개가 접힌 모양보다 왼쪽·오른쪽으로 더 나간 폭.
    public var leftWing: CGFloat { max(0, resting.lowerBound - withWings.lowerBound) }
    public var rightWing: CGFloat { max(0, withWings.upperBound - resting.upperBound) }
}

/// 화면마다 아일랜드가 메뉴바에서 차지하는 범위를 앱 전체에 알린다.
///
/// 아일랜드는 접힌(오래 떠 있는) 모양이 바뀔 때만 알리고(재생·일시정지가 잇달아 바뀌면 잠깐 기다렸다 한 번),
/// 잠깐 뜨는 날개·알림 카드·펼침은 알리지 않는다. 그래서 이 값을 보는 쪽은 이벤트마다 출렁이지 않는다.
@MainActor
public final class IslandFootprints: ObservableObject {
    public static let shared = IslandFootprints()
    /// 값이 바뀌면 (SwiftUI 밖에서 보는 쪽용).
    public static let didChange = Notification.Name("IslandFootprints.didChange")

    /// 디스플레이 번호(NSScreenNumber) → 범위.
    @Published public private(set) var byDisplay: [CGDirectDisplayID: IslandMenuBarFootprint] = [:]

    public init() {}

    /// 아일랜드를 띄운 화면 전체의 값을 한 번에 바꾼다 (빠진 화면은 지운다).
    public func replaceAll(_ footprints: [CGDirectDisplayID: IslandMenuBarFootprint]) {
        guard footprints != byDisplay else { return }
        byDisplay = footprints
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    public func footprint(for screen: NSScreen) -> IslandMenuBarFootprint? {
        screen.displayID.flatMap { byDisplay[$0] }
    }
}

public extension NSScreen {
    /// CoreGraphics 디스플레이 번호.
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
