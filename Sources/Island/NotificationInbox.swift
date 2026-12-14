import AppKit
import Foundation
import IsletCore

/// 알림을 보낸 앱을 직접 열었을 때 목록에서 어떻게 할지.
public enum NotificationSeenBehavior: String, Codable, CaseIterable, Sendable {
    /// 그 앱 알림을 목록에서 지운다.
    case remove
    /// 지우지 않고 읽음으로만 표시 (배지에서 빠짐).
    case markRead
    /// 그대로 둔다.
    case keep

    public var title: String {
        switch self {
        case .remove: "앱을 열면 그 앱 알림 지우기"
        case .markRead: "지우지 않고 읽음 표시만"
        case .keep: "그대로 두기"
        }
    }
}

/// 아일랜드에 보여 준 다른 앱 알림 목록 (펼친 아일랜드 '알림' 탭).
/// 알림 센터의 데이터베이스는 읽지 않고, 화면에 뜬 배너에서 읽은 것만 담는다.
/// 이 Mac 에만 저장해(Application Support/Islet/Notifications) 재시작 후에도 최근 목록을 유지하며,
/// 보관 개수·기간(설정)을 넘은 것은 자동으로 지운다.
@MainActor
public final class NotificationInbox: ObservableObject {
    public struct Item: Identifiable, Equatable, Codable, Sendable {
        public var id: UUID
        public let appName: String
        public let appBundleIdentifier: String?
        public let title: String
        public let subtitle: String?
        public let body: String?
        public let date: Date
        /// 알림 센터 배너의 식별자 (배너가 아직 떠 있으면 그 배너를 누르거나 닫는 데 쓴다).
        public var bannerID: String?
        public var isRead: Bool

        public init(id: UUID = UUID(), appName: String, appBundleIdentifier: String?, title: String, subtitle: String?, body: String?,
                    date: Date = Date(), bannerID: String? = nil, isRead: Bool = false) {
            self.id = id
            self.appName = appName
            self.appBundleIdentifier = appBundleIdentifier
            self.title = title
            self.subtitle = subtitle
            self.body = body
            self.date = date
            self.bannerID = bannerID
            self.isRead = isRead
        }

        /// 오른쪽 날개·목록 둘째 줄: 부제목과 본문을 이어 붙인 한 줄.
        public var message: String {
            [subtitle, body].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }

        /// 앱별 묶음 키 (번들 ID, 모르면 앱 이름).
        public var groupKey: String { appBundleIdentifier ?? "name:" + appName }
    }

    /// 앱 하나의 알림 묶음 (최근 것이 위).
    public struct Group: Identifiable, Equatable, Sendable {
        public var id: String
        public var appName: String
        public var appBundleIdentifier: String?
        public var items: [Item]
        public var unreadCount: Int { items.filter { !$0.isRead }.count }
    }

    /// 보관 규칙: 최대 개수와 최대 기간.
    public struct Retention: Equatable, Sendable {
        public var maxCount: Int
        public var maxAge: TimeInterval
        public init(maxCount: Int, maxAge: TimeInterval) {
            self.maxCount = maxCount
            self.maxAge = maxAge
        }
        public static let standard = Retention(maxCount: 50, maxAge: 3 * 86_400)
    }

    @Published public private(set) var items: [Item] = []
    /// 마지막으로 들어온 시각 (펼칠 때 '알림' 탭을 먼저 보여 줄지).
    @Published public private(set) var lastArrival: Date?
    public var retention: Retention {
        didSet { if retention != oldValue { prune(); save() } }
    }
    /// 지울 때 알림 센터의 배너도 닫기 (기능이 연결). 닫았으면 true.
    public var onDismissNative: ((Item) -> Bool)?

    /// 목록의 알림을 눌렀을 때 (기능이 연결: 배너가 있으면 그 대화로, 없으면 앱 열기).
    public var onOpen: ((Item) -> Void)?

    private let fileURL: URL?
    private var pruneTimer: Timer?

    /// - Parameter fileURL: nil 이면 저장하지 않는다 (테스트·미리보기).
    public init(fileURL: URL? = nil, retention: Retention = .standard) {
        self.fileURL = fileURL
        self.retention = retention
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([Item].self, from: data) {
            items = stored.sorted { $0.date > $1.date }
            // 예전 버전이 0755/0644 로 만든 목록도 본인만 읽게 고치고 백업에서 뺀다.
            try? PrivateStorage.prepareDirectory(fileURL.deletingLastPathComponent(), excludeFromBackup: true,
                                                 base: fileURL.deletingLastPathComponent().deletingLastPathComponent())
            PrivateStorage.restrictFile(fileURL)
            prune()
        }
    }

    /// 보관 기간 정리를 주기적으로 (기본 10분마다). 새 알림이 오지 않아도 기간이 지난 알림이 남지 않게.
    public func startAutoPrune(interval: TimeInterval = 600) {
        pruneTimer?.invalidate()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.prune() }
        }
        prune()
    }

    public func stopAutoPrune() {
        pruneTimer?.invalidate()
        pruneTimer = nil
    }

    /// 기본 저장 위치: ~/Library/Application Support/Islet/Notifications/inbox.json
    public static var defaultFileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Islet/Notifications/inbox.json")
    }

    // MARK: 계산

    /// 안 읽은 알림 건수.
    public var unreadCount: Int { items.filter { !$0.isRead }.count }

    /// 안 읽은 알림이 있는 앱 수 (접힌 노치·상태 줄 배지). 같은 앱에서 여러 건 와도 1로 센다.
    public var unreadAppCount: Int { Self.unreadAppCount(items) }

    /// 안 읽은 알림이 있는 앱 수 (순수 계산 — 테스트 대상). 번들 ID 를 모르는 알림은 한 건마다 앱 하나로 센다.
    nonisolated public static func unreadAppCount(_ items: [Item]) -> Int {
        var bundles = Set<String>()
        var unknown = 0
        for item in items where !item.isRead {
            if let bid = item.appBundleIdentifier { bundles.insert(bid) } else { unknown += 1 }
        }
        return bundles.count + unknown
    }

    /// 앱별 묶음: 최근 알림이 온 앱부터 (순수 계산 — 테스트 대상).
    public var groups: [Group] { Self.group(items) }

    nonisolated public static func group(_ items: [Item]) -> [Group] {
        var order: [String] = []
        var map: [String: Group] = [:]
        for item in items.sorted(by: { $0.date > $1.date }) {
            let key = item.groupKey
            if map[key] == nil {
                order.append(key)
                map[key] = Group(id: key, appName: item.appName, appBundleIdentifier: item.appBundleIdentifier, items: [])
            }
            map[key]?.items.append(item)
        }
        return order.compactMap { map[$0] }
    }

    /// 최근(기본 8초 안)에 알림이 들어왔는지.
    public func hasRecentArrival(within seconds: TimeInterval = 8, now: Date = Date()) -> Bool {
        guard let lastArrival else { return false }
        return now.timeIntervalSince(lastArrival) <= seconds
    }

    // MARK: 바꾸기

    public func add(_ item: Item) {
        items.insert(item, at: 0)
        lastArrival = item.date
        prune()
        save()
    }

    /// 새 알림 받기. 보낸 앱이 지금 맨 앞(포커스된) 앱이면 사용자가 이미 보고 있으므로
    /// `.remove` 는 목록에 쌓지 않고, `.markRead` 는 읽음으로 넣는다 (노치에 잠깐 띄우는 건 호출하는 쪽이 따로 한다).
    /// 번들 ID 를 모르는 알림과 `.keep` 은 그대로 쌓는다. 목록에 들어갔으면 true.
    @discardableResult
    public func receive(_ item: Item, frontmostBundleIdentifier: String?, behavior: NotificationSeenBehavior) -> Bool {
        var item = item
        if let bid = item.appBundleIdentifier, bid == frontmostBundleIdentifier {
            switch behavior {
            case .remove: return false
            case .markRead: item.isRead = true
            case .keep: break
            }
        }
        add(item)
        return true
    }

    /// 하나 지우기. 알림 센터 배너가 아직 떠 있으면 그것도 닫는다 (닫았으면 true).
    @discardableResult
    public func remove(_ id: UUID) -> Bool {
        guard let item = items.first(where: { $0.id == id }) else { return false }
        let closed = dismissNative([item])
        items.removeAll { $0.id == id }
        save()
        return closed > 0
    }

    /// 한 앱의 알림 모두 지우기.
    @discardableResult
    public func removeGroup(_ key: String) -> Int {
        let removing = items.filter { $0.groupKey == key }
        let closed = dismissNative(removing)
        items.removeAll { $0.groupKey == key }
        save()
        return closed
    }

    /// 알림을 보낸 앱을 사용자가 직접 열어 확인했을 때: 그 앱 알림을 지우거나 읽음으로만 표시한다.
    /// 알림 센터 배너는 건드리지 않는다 (앱이 스스로 거둬들인다). 바뀐 알림 수를 돌려준다.
    @discardableResult
    public func appWasSeen(bundleIdentifier: String, behavior: NotificationSeenBehavior) -> Int {
        let key = bundleIdentifier
        switch behavior {
        case .keep:
            return 0
        case .markRead:
            var changed = 0
            for i in items.indices where items[i].appBundleIdentifier == key && !items[i].isRead {
                items[i].isRead = true
                changed += 1
            }
            if changed > 0 { save() }
            return changed
        case .remove:
            let before = items.count
            items.removeAll { $0.appBundleIdentifier == key }
            let removed = before - items.count
            if removed > 0 { save() }
            return removed
        }
    }

    /// 그 앱의 알림이 목록에 있는지.
    public func hasItems(from bundleIdentifier: String) -> Bool {
        items.contains { $0.appBundleIdentifier == bundleIdentifier }
    }

    /// 모두 지우기.
    @discardableResult
    public func clear() -> Int {
        let closed = dismissNative(items)
        items.removeAll()
        save()
        return closed
    }

    /// 모두 읽음 (알림 탭을 열었을 때).
    public func markAllRead() {
        guard items.contains(where: { !$0.isRead }) else { return }
        for i in items.indices { items[i].isRead = true }
        save()
    }

    public func markRead(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), !items[i].isRead else { return }
        items[i].isRead = true
        save()
    }

    /// 보관 규칙 적용: 기간이 지난 것과 개수를 넘은 오래된 것을 지운다.
    public func prune(now: Date = Date()) {
        let before = items.count
        items.removeAll { now.timeIntervalSince($0.date) > retention.maxAge }
        if items.count > retention.maxCount { items.removeLast(items.count - retention.maxCount) }
        if items.count != before { save() }
    }

    /// 알림을 눌렀을 때: 연결된 동작이 없으면 앱만 연다.
    public func open(_ item: Item) {
        if let onOpen { onOpen(item) } else { markRead(item.id); Self.openApp(item) }
    }

    /// 알림을 보낸 앱 열기.
    public static func openApp(_ item: Item) {
        guard let bid = item.appBundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    private func dismissNative(_ removing: [Item]) -> Int {
        guard let onDismissNative else { return 0 }
        return removing.filter { $0.bannerID != nil && onDismissNative($0) }.count
    }

    private func save() {
        guard let fileURL else { return }
        do {
            // 알림 본문이 들어 있으므로 본인만 읽게 (폴더 0700 · 파일 0600, 백업 제외).
            let folder = fileURL.deletingLastPathComponent()
            try PrivateStorage.prepareDirectory(folder, excludeFromBackup: true, base: folder.deletingLastPathComponent())
            try PrivateStorage.write(try JSONEncoder().encode(items), to: fileURL)
        } catch {
            IsletLog.notifications.error("알림 목록 저장 실패: \(error.localizedDescription, privacy: .public)")
        }
    }
}
