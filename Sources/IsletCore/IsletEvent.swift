import Foundation

/// 아일랜드에 잠깐 띄울 이벤트 (잠자기 방지 켜짐, 입력기 전환, 곡 변경, 충전 연결 등).
public struct IsletEvent: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case keepAwake, inputSource, keyboardClean, music, power, bluetooth, volume, brightness, appNotification, screenshot, color, download, microphone, general

        public var title: String {
            switch self {
            case .keepAwake: "잠자기 방지"
            case .inputSource: "입력기 전환"
            case .keyboardClean: "키보드 청소"
            case .music: "곡 변경"
            case .power: "충전·배터리"
            case .bluetooth: "블루투스 기기"
            case .volume: "볼륨"
            case .brightness: "밝기"
            case .appNotification: "다른 앱 알림"
            case .screenshot: "스크린샷"
            case .color: "색상 추출"
            case .download: "받은 파일"
            case .microphone: "마이크·카메라"
            case .general: "기타"
            }
        }
    }

    public var kind: Kind
    public var symbol: String
    public var title: String
    public var detail: String?
    /// 0...1 이면 진행 막대(볼륨·밝기 등)를 표시.
    public var progress: Double?
    /// 왼쪽 날개에 그 앱 아이콘을 쓰고, 누르면 그 앱을 연다 (다른 앱 알림).
    public var appBundleIdentifier: String?
    /// 보여 줄 시간 (nil = 기본 2.2초).
    public var duration: TimeInterval?
    /// 왼쪽 날개에 아이콘 대신 보일 그림 파일 (스크린샷 썸네일).
    public var imagePath: String?
    /// 왼쪽 날개에 아이콘 대신 보일 색 견본 ("#RRGGBB").
    public var colorHex: String?
    /// 왼쪽 날개에 파일 아이콘을 보이고 그 아이콘을 끌면 이 파일들을 끌어낸다 (받은 파일).
    public var filePaths: [String]?

    public init(kind: Kind, symbol: String, title: String, detail: String? = nil, progress: Double? = nil,
                appBundleIdentifier: String? = nil, duration: TimeInterval? = nil, imagePath: String? = nil, colorHex: String? = nil,
                filePaths: [String]? = nil) {
        self.kind = kind
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.progress = progress
        self.appBundleIdentifier = appBundleIdentifier
        self.duration = duration
        self.imagePath = imagePath
        self.colorHex = colorHex
        self.filePaths = filePaths
    }
}

/// 기능 모듈 → 아일랜드 이벤트 전달 통로. 모듈끼리 직접 의존하지 않도록 NotificationCenter 를 쓴다.
public enum IsletEvents {
    public static let notification = Notification.Name("IsletEvent")
    private static let key = "event"

    @MainActor
    public static func post(_ event: IsletEvent) {
        NotificationCenter.default.post(name: notification, object: nil, userInfo: [key: EventBox(event)])
    }

    public static func event(from note: Notification) -> IsletEvent? {
        (note.userInfo?[key] as? EventBox)?.event
    }

    private final class EventBox: NSObject {
        let event: IsletEvent
        init(_ event: IsletEvent) { self.event = event }
    }
}
