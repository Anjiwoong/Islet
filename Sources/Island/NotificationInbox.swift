import AppKit
import Foundation

/// 이번 실행 동안 아일랜드에 보여 준 다른 앱 알림 (펼친 아일랜드 '알림' 탭).
/// 알림 센터의 데이터베이스는 읽지 않고, 화면에 뜬 배너에서 읽은 것만 메모리에 잠깐 둔다.
@MainActor
public final class NotificationInbox: ObservableObject {
    public struct Item: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let appName: String
        public let appBundleIdentifier: String?
        public let title: String
        public let subtitle: String?
        public let body: String?
        public let date: Date

        public init(appName: String, appBundleIdentifier: String?, title: String, subtitle: String?, body: String?, date: Date = Date()) {
            self.appName = appName
            self.appBundleIdentifier = appBundleIdentifier
            self.title = title
            self.subtitle = subtitle
            self.body = body
            self.date = date
        }

        /// 오른쪽 날개·목록 둘째 줄: 부제목과 본문을 이어 붙인 한 줄.
        public var message: String {
            [subtitle, body].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    public static let maximumItems = 30
    @Published public private(set) var items: [Item] = []
    /// 마지막으로 들어온 시각 (펼칠 때 '알림' 탭을 먼저 보여 줄지).
    @Published public private(set) var lastArrival: Date?

    public init() {}

    public func add(_ item: Item) {
        items.insert(item, at: 0)
        if items.count > Self.maximumItems { items.removeLast(items.count - Self.maximumItems) }
        lastArrival = item.date
    }

    public func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    public func clear() { items.removeAll() }

    /// 최근(기본 8초 안)에 알림이 들어왔는지.
    public func hasRecentArrival(within seconds: TimeInterval = 8, now: Date = Date()) -> Bool {
        guard let lastArrival else { return false }
        return now.timeIntervalSince(lastArrival) <= seconds
    }

    /// 알림을 보낸 앱 열기.
    public static func open(_ item: Item) {
        guard let bid = item.appBundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }
}
