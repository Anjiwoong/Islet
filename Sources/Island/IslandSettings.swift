import Foundation
import IsletCore

/// 아일랜드 설정. 변경 즉시 저장된다.
@MainActor
public final class IslandSettings: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        /// 화면별로 사용자가 직접 켜거나 끈 값 (디스플레이 UUID → 켬/끔).
        /// 없는 화면은 기본값: 노치 화면만 켬, 외장 모니터 등 노치 없는 화면은 끔.
        public var screenOverrides: [String: Bool] = [:]
        public var placement: IslandPlacement = .overMenuBar
        /// 노치 화면이 하나도 없을 때(뚜껑 닫고 외장만 쓸 때) 이벤트만 주 모니터 상단에 잠깐 표시.
        public var eventsOnMainScreenWithoutNotch = false
        /// 저장 형식 버전. 현재 버전보다 낮은 저장값은 기본값으로 초기화한다.
        /// v2: 노치 없는 화면 기본 위치 '메뉴바 아래' → '노치처럼 맨 위'
        /// v3: 기본 표시 화면을 '모든 화면' → '노치 화면만'
        public var layoutVersion = Values.currentVersion
        public static let currentVersion = 3
        public var hideInFullscreen = true
        public var expandOnHover = true
        public var showMusic = true
        /// 표시하지 않을 이벤트 종류.
        public var mutedEvents: Set<IsletEvent.Kind> = []
    }

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?()
        }
    }
    public var onChange: (() -> Void)?

    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "island.settings") {
        storage = CodableDefaults(key: key, defaults: defaults)
        // 예전 형식(필드가 달라 디코딩 실패)이거나 낮은 버전이면 한 번 기본값으로 초기화한다.
        if let stored = storage.load(), stored.layoutVersion >= Values.currentVersion {
            values = stored
        } else {
            values = Values()
        }
    }

    /// 아일랜드를 이 화면에 띄울지. 직접 바꾼 적 없으면 노치 화면만 켠다.
    public func isEnabled(screen id: String, hasNotch: Bool) -> Bool {
        values.screenOverrides[id] ?? hasNotch
    }

    public func setEnabled(_ enabled: Bool, screen id: String, hasNotch: Bool) {
        // 기본값과 같으면 기록을 지워 기본 동작을 따르게 한다.
        values.screenOverrides[id] = enabled == hasNotch ? nil : enabled
    }

    public func shows(_ kind: IsletEvent.Kind) -> Bool { !values.mutedEvents.contains(kind) }

    public func setShows(_ shows: Bool, _ kind: IsletEvent.Kind) {
        if shows { values.mutedEvents.remove(kind) } else { values.mutedEvents.insert(kind) }
    }
}
