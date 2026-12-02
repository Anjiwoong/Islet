import Foundation
import IsletCore

/// 아일랜드 설정. 변경 즉시 저장된다.
@MainActor
public final class IslandSettings: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        /// 끈 화면의 디스플레이 UUID.
        public var disabledScreens: Set<String> = []
        public var placement: IslandPlacement = .overMenuBar
        /// 저장 형식 버전. 필드가 바뀌면 예전 저장값은 디코딩에 실패해 기본값으로 돌아간다
        /// (v2: 노치 없는 화면 기본 위치를 '메뉴바 아래' → '노치처럼 맨 위'로 변경).
        public var layoutVersion = 2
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
        values = storage.load() ?? Values()
    }

    public func isEnabled(screen id: String) -> Bool { !values.disabledScreens.contains(id) }

    public func setEnabled(_ enabled: Bool, screen id: String) {
        if enabled { values.disabledScreens.remove(id) } else { values.disabledScreens.insert(id) }
    }

    public func shows(_ kind: IsletEvent.Kind) -> Bool { !values.mutedEvents.contains(kind) }

    public func setShows(_ shows: Bool, _ kind: IsletEvent.Kind) {
        if shows { values.mutedEvents.remove(kind) } else { values.mutedEvents.insert(kind) }
    }
}
