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
        /// 외부 모니터(노치 없는 화면)에서 아일랜드 크기. 기본: 화면에 맞춰 자동.
        public var externalSize: IslandExternalSize = .auto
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
        /// 다른 앱 알림을 아일랜드에 표시 (손쉬운 사용 권한 필요).
        public var showAppNotifications = true
        /// 아일랜드에 띄운 알림은 시스템 배너를 화면 밖으로 치워 아일랜드에만 보이게.
        public var hideSystemBanners = false
        /// 볼륨·밝기 키를 Islet 이 직접 처리해 시스템 기본 표시 없이 아일랜드에만 보이기 (손쉬운 사용 권한 필요, 기본 꺼짐).
        public var replaceSystemHUD = false
        /// 알림을 받을 앱을 정하는 방식 (기본: 모든 앱, 제외 목록 사용).
        public var notificationAppFilter: NotificationAppFilterMode = .all
        /// '모든 앱' 일 때 아일랜드에 표시하지 않을 앱 (번들 ID).
        public var excludedNotificationApps: [String] = []
        /// '고른 앱만' 일 때 아일랜드에 표시할 앱 (번들 ID). 제외 목록과 따로 둬 방식을 바꿔도 둘 다 남는다.
        public var allowedNotificationApps: [String] = []
        /// 알림을 보여 주는 시간(초).
        public var notificationSeconds: Double = 5
        /// 파일을 노치로 끌어 와 보관 (펼친 아일랜드 '보관함' 탭).
        public var shelfEnabled = true
        /// 보관 방식: 참조 또는 복사.
        public var shelfMode: ShelfStorageMode = .reference
        /// 알림 목록 보관 개수·기간(일).
        public var notificationKeepCount = 50
        public var notificationKeepDays = 3
        /// 안 읽은 알림이 있으면 접힌 노치 옆에 개수 배지.
        public var showUnreadBadge = true
        /// 알림을 보낸 앱을 직접 열어 확인하면 (기본: 그 앱 알림 지우기).
        public var seenBehavior: NotificationSeenBehavior = .remove
        /// 새 스크린샷을 노치 날개에 썸네일로 표시하고 최근 몇 장을 '스크린샷' 탭에 모으기.
        public var screenshotsEnabled = true
        public var screenshotKeepCount = 6
        public static let screenshotKeepChoices = [3, 6, 10, 20]
        /// 다운로드 폴더에 새로 받은 파일을 날개에 잠깐 보여 주고 '받은 파일' 화면에 모으기 (폴더 접근 확인이 뜨므로 기본 꺼짐).
        public var downloadsEnabled = false
        public var downloadsKeepCount = 10
        public static let downloadsKeepChoices = [5, 10, 20]

        public static let keepCountChoices = [20, 50, 100, 200]
        public static let keepDayChoices = [1, 3, 7, 30]

        public var notificationRetention: NotificationInbox.Retention {
            .init(maxCount: notificationKeepCount, maxAge: TimeInterval(notificationKeepDays) * 86_400)
        }

        public init() {}

        // 새 항목이 생겨도 예전 저장값(나머지 설정)이 초기화되지 않도록 없는 키는 기본값으로 읽는다.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            screenOverrides = try c.decodeIfPresent([String: Bool].self, forKey: .screenOverrides) ?? d.screenOverrides
            placement = try c.decodeIfPresent(IslandPlacement.self, forKey: .placement) ?? d.placement
            eventsOnMainScreenWithoutNotch = try c.decodeIfPresent(Bool.self, forKey: .eventsOnMainScreenWithoutNotch) ?? d.eventsOnMainScreenWithoutNotch
            externalSize = (try? c.decodeIfPresent(IslandExternalSize.self, forKey: .externalSize)) ?? d.externalSize
            layoutVersion = try c.decodeIfPresent(Int.self, forKey: .layoutVersion) ?? 0
            hideInFullscreen = try c.decodeIfPresent(Bool.self, forKey: .hideInFullscreen) ?? d.hideInFullscreen
            expandOnHover = try c.decodeIfPresent(Bool.self, forKey: .expandOnHover) ?? d.expandOnHover
            showMusic = try c.decodeIfPresent(Bool.self, forKey: .showMusic) ?? d.showMusic
            // 모르는 이벤트 종류가 섞여 있어도 나머지는 살린다.
            let muted = (try? c.decodeIfPresent([String].self, forKey: .mutedEvents)) ?? nil
            mutedEvents = Set((muted ?? []).compactMap(IsletEvent.Kind.init(rawValue:)))
            showAppNotifications = try c.decodeIfPresent(Bool.self, forKey: .showAppNotifications) ?? d.showAppNotifications
            hideSystemBanners = try c.decodeIfPresent(Bool.self, forKey: .hideSystemBanners) ?? d.hideSystemBanners
            replaceSystemHUD = try c.decodeIfPresent(Bool.self, forKey: .replaceSystemHUD) ?? d.replaceSystemHUD
            notificationAppFilter = (try? c.decodeIfPresent(NotificationAppFilterMode.self, forKey: .notificationAppFilter)) ?? d.notificationAppFilter
            excludedNotificationApps = try c.decodeIfPresent([String].self, forKey: .excludedNotificationApps) ?? d.excludedNotificationApps
            allowedNotificationApps = try c.decodeIfPresent([String].self, forKey: .allowedNotificationApps) ?? d.allowedNotificationApps
            notificationSeconds = try c.decodeIfPresent(Double.self, forKey: .notificationSeconds) ?? d.notificationSeconds
            shelfEnabled = try c.decodeIfPresent(Bool.self, forKey: .shelfEnabled) ?? d.shelfEnabled
            shelfMode = (try? c.decodeIfPresent(ShelfStorageMode.self, forKey: .shelfMode)) ?? d.shelfMode
            notificationKeepCount = try c.decodeIfPresent(Int.self, forKey: .notificationKeepCount) ?? d.notificationKeepCount
            notificationKeepDays = try c.decodeIfPresent(Int.self, forKey: .notificationKeepDays) ?? d.notificationKeepDays
            showUnreadBadge = try c.decodeIfPresent(Bool.self, forKey: .showUnreadBadge) ?? d.showUnreadBadge
            seenBehavior = (try? c.decodeIfPresent(NotificationSeenBehavior.self, forKey: .seenBehavior)) ?? d.seenBehavior
            screenshotsEnabled = try c.decodeIfPresent(Bool.self, forKey: .screenshotsEnabled) ?? d.screenshotsEnabled
            screenshotKeepCount = try c.decodeIfPresent(Int.self, forKey: .screenshotKeepCount) ?? d.screenshotKeepCount
            downloadsEnabled = try c.decodeIfPresent(Bool.self, forKey: .downloadsEnabled) ?? d.downloadsEnabled
            downloadsKeepCount = try c.decodeIfPresent(Int.self, forKey: .downloadsKeepCount) ?? d.downloadsKeepCount
        }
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
