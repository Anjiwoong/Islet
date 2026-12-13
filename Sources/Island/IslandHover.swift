import CoreGraphics
import Foundation
import IsletCore

/// 아일랜드 위 커서·클릭 판단 (순수 로직 — 테스트 대상).
///
/// 닫힘 규칙: 펼친 아일랜드는 커서가 그 안(가장자리 여유 포함)에 있는 동안 어떤 경우에도 접히지 않는다.
/// 안쪽 클릭(버튼·빈 곳·여백)도 닫지 않는다. 커서가 영역을 벗어나 `collapseGrace` 동안 돌아오지 않을 때만 접히고,
/// 그 사이 다시 들어오면 취소된다. 마우스 버튼을 누르고 있는 동안(버튼 누르기·진행 막대 끌기)에는 바깥으로 나가도 접지 않는다.
/// 호버로 펼쳤든 클릭으로 펼쳤든 같다. 메뉴바 패널처럼 커서가 밖에 있는 채로 연 경우는 커서가 한 번 들어왔다 나가거나
/// 바깥을 클릭해야 닫힌다.
enum IslandHover {
    struct State: Equatable {
        /// 커서가 지금 모양 안에 있는지 (`IslandHitRegion.contains`).
        var inside: Bool
        var isExpanded: Bool
        /// 펼친 뒤 커서가 한 번이라도 안에 들어왔는지 (`wasInside`).
        var wasInside = true
        /// 마우스 버튼을 누르고 있는지.
        var isMouseDown = false
        /// 날개·알림 카드가 떠 있다 (올려 둔 동안 사라지는 타이머를 멈춘다).
        var isNotification = false
        /// 다른 앱 알림 카드가 떠 있다 (올려도 펼치지 않는다).
        var isCard = false
    }

    enum Action: Equatable { case expand, collapse, none }

    /// 올렸을 때 펼치기까지 기다리는 시간 (스쳐 지나갈 때 펼치지 않게).
    static let expandDelay: TimeInterval = 0.18
    /// 커서가 펼친 아일랜드를 벗어난 뒤 접기까지의 유예.
    static let collapseGrace: TimeInterval = 0.4

    static func delay(for action: Action) -> TimeInterval {
        switch action {
        case .expand: expandDelay
        case .collapse: collapseGrace
        case .none: 0
        }
    }

    /// - Parameter expandOnHover: 올리면 펼치기 설정 (끄면 클릭으로만 펼친다). 접히는 규칙은 설정과 상관없이 같다.
    static func action(for state: State, expandOnHover: Bool = true) -> Action {
        if state.isCard { return .none }
        guard state.isExpanded else { return state.inside && expandOnHover ? .expand : .none }
        if state.inside || state.isMouseDown || !state.wasInside { return .none }
        return .collapse
    }

    /// 펼친 뒤 커서가 들어온 적이 있는지 갱신 (접히면 지운다).
    static func wasInside(previous: Bool, inside: Bool, isExpanded: Bool) -> Bool {
        isExpanded && (previous || inside)
    }

    /// 예약된 펼침·접힘. 같은 동작이 이어지는 동안은 처음 정한 시각을 지키고, 동작이 바뀌거나 없어지면 새로 정하거나 지운다.
    struct Pending: Equatable {
        var action: Action
        var deadline: TimeInterval

        static func next(_ current: Pending?, action: Action, now: TimeInterval) -> Pending? {
            guard action != .none else { return nil }
            if let current, current.action == action { return current }
            return Pending(action: action, deadline: now + IslandHover.delay(for: action))
        }

        func isDue(now: TimeInterval) -> Bool { now >= deadline }
    }

    /// 위치를 계속 봐야 하는지: 펼쳐 둔 동안(벗어나는지), 올려 두고 아직 안 펼쳤을 때, 날개·카드에 올려 둔 동안, 예약이 있을 때.
    /// 아무 일도 없으면 타이머를 끄고 창의 추적 영역 이벤트만 기다린다.
    static func needsTracking(_ states: [State], pendingWork: Bool, expandOnHover: Bool = true) -> Bool {
        pendingWork || states.contains { s in
            s.isExpanded || (s.inside && (s.isNotification || (expandOnHover && !s.isCard)))
        }
    }

    /// 날개·알림 카드에 커서가 있는 동안은 저절로 접히는 타이머를 멈춘다.
    static func pausesNotice(_ state: State) -> Bool {
        state.inside && state.isNotification
    }
}

/// 커서·클릭이 아일랜드 안인지 (가장자리 여유 포함).
enum IslandHitRegion {
    /// 접힌 모양·날개: 이만큼 바깥까지 올린 것으로 본다.
    static let collapsedMargin: CGFloat = 4
    /// 펼친 패널: 가장자리를 살짝 벗어난 커서·클릭도 안으로 본다.
    static let expandedMargin: CGFloat = 8

    static func contains(_ point: CGPoint, frame: CGRect, isExpanded: Bool) -> Bool {
        let margin = isExpanded ? expandedMargin : collapsedMargin
        return frame.insetBy(dx: -margin, dy: -margin).contains(point)
    }

    /// 이 클릭이 펼친 아일랜드를 닫는 바깥 클릭인지.
    static func closesOnClick(at point: CGPoint, frame: CGRect, isExpanded: Bool) -> Bool {
        isExpanded && !contains(point, frame: frame, isExpanded: true)
    }
}

/// 아일랜드(창 안)를 눌렀을 때 할 일 (순수 로직 — 테스트 대상).
enum IslandTap {
    enum Action: Equatable {
        /// 다른 앱 알림: 보낸 앱 열기.
        case openApp(String)
        /// 스크린샷·받은 파일 날개: 그 화면을 펼친다.
        case openTab(IslandTab)
        case expand
        /// 펼친 아일랜드 안쪽 클릭: 아무것도 하지 않는다 (닫지 않음).
        case none
    }

    static func action(mode: IslandGeometry.Mode, event: IsletEvent?) -> Action {
        if mode.isNotification, let bid = event?.appBundleIdentifier { return .openApp(bid) }
        if mode.isNotification, let kind = event?.kind, let tab = IslandTab.forEvent(kind) { return .openTab(tab) }
        return mode == .expanded ? .none : .expand
    }
}
