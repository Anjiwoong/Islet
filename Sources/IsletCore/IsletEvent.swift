import Foundation

/// 아일랜드에 잠깐 띄울 이벤트 (잠자기 방지 켜짐, 입력기 전환, 곡 변경, 충전 연결 등).
public struct IsletEvent: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case keepAwake, inputSource, keyboardClean, music, power, bluetooth, volume, brightness, general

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

    public init(kind: Kind, symbol: String, title: String, detail: String? = nil, progress: Double? = nil) {
        self.kind = kind
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.progress = progress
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
