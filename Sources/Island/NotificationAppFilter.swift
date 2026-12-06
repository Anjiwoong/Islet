import Foundation
import IsletCore

/// 다른 앱 알림을 어느 앱에서 받을지.
public enum NotificationAppFilterMode: String, Codable, CaseIterable, Sendable {
    /// 모든 앱에서 받고, 제외 목록의 앱만 뺀다 (기본).
    case all
    /// 고른 앱(허용 목록)에서만 받는다.
    case selected

    public var title: String {
        switch self {
        case .all: "모든 앱 (고른 앱만 빼기)"
        case .selected: "고른 앱만"
        }
    }
}

/// 알림을 아일랜드에 보여 줄지 거르는 판단 (순수 함수 — 테스트 대상).
public enum NotificationAppFilter {
    /// - Parameters:
    ///   - bundleIdentifier: 알림을 보낸 앱. 배너에서 앱을 알아내지 못했으면 nil.
    ///   - excluded: '모든 앱' 일 때 뺄 앱 (번들 ID).
    ///   - allowed: '고른 앱만' 일 때 받을 앱 (번들 ID). 비어 있으면 아무 알림도 받지 않는다.
    /// - Returns: 보여 줄지. '고른 앱만' 에서는 보낸 앱을 알 수 없는 알림도 보여 주지 않는다.
    public static func allows(bundleIdentifier: String?, mode: NotificationAppFilterMode,
                              excluded: [String], allowed: [String]) -> Bool {
        switch mode {
        case .all:
            guard let bundleIdentifier else { return true }
            return !excluded.contains(bundleIdentifier)
        case .selected:
            guard let bundleIdentifier else { return false }
            return allowed.contains(bundleIdentifier)
        }
    }

    /// 설정값으로 판단.
    public static func allows(bundleIdentifier: String?, settings values: IslandSettings.Values) -> Bool {
        allows(bundleIdentifier: bundleIdentifier, mode: values.notificationAppFilter,
               excluded: values.excludedNotificationApps, allowed: values.allowedNotificationApps)
    }

    /// 허용 목록 모드인데 고른 앱이 없어 아무 알림도 뜨지 않는 상태인지.
    public static func blocksEverything(_ values: IslandSettings.Values) -> Bool {
        values.notificationAppFilter == .selected && values.allowedNotificationApps.isEmpty
    }
}

/// 알림 받을 앱 고르기 목록 (설정 › 아일랜드 › 다른 앱 알림의 '앱 고르기').
/// 최근에 알림을 보낸 앱을 맨 위에 묶고, 나머지 설치된 앱을 이름순으로 둔다 (순수 계산 — 테스트 대상).
public enum NotificationAppPicker {
    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: String { bundleIdentifier }
        public let bundleIdentifier: String
        public let name: String
        /// 설치된 앱의 경로 (아이콘용). 설치돼 있지 않거나 찾지 못했으면 nil.
        public let path: String?

        public init(bundleIdentifier: String, name: String, path: String?) {
            self.bundleIdentifier = bundleIdentifier
            self.name = name
            self.path = path
        }
    }

    public struct Sections: Equatable, Sendable {
        /// 최근에 알림을 보낸 앱 (최근 순).
        public var recent: [Entry]
        /// 나머지 설치된 앱과, 목록에 들어 있지만 설치돼 있지 않은 앱 (이름순).
        public var others: [Entry]
    }

    /// - Parameters:
    ///   - installed: 설치된 앱 (`AppCatalogMonitor`).
    ///   - recent: 받은 알림 목록 (순서 무관 — 날짜로 최근 순 정렬).
    ///   - listed: 지금 목록(제외 또는 허용)에 든 번들 ID. 설치돼 있지 않아도 빼지 않고 보여 준다.
    ///   - query: 검색어 (이름·번들 ID).
    ///   - hidden: 목록에 보이지 않을 앱 (Islet 자신).
    public static func sections(installed: [InstalledApp], recent: [NotificationInbox.Item], listed: [String],
                                query: String, hidden: Set<String> = []) -> Sections {
        var byBID: [String: InstalledApp] = [:]
        for app in installed {
            if let bid = app.bundleIdentifier, byBID[bid] == nil { byBID[bid] = app }
        }
        var seen = hidden
        var recentEntries: [Entry] = []
        for item in recent.sorted(by: { $0.date > $1.date }) {
            guard let bid = item.appBundleIdentifier, seen.insert(bid).inserted else { continue }
            let app = byBID[bid]
            recentEntries.append(Entry(bundleIdentifier: bid, name: app?.name ?? item.appName, path: app?.path))
        }
        var others: [Entry] = []
        for app in installed {
            guard let bid = app.bundleIdentifier, seen.insert(bid).inserted else { continue }
            others.append(Entry(bundleIdentifier: bid, name: app.name, path: app.path))
        }
        for bid in listed where seen.insert(bid).inserted {
            others.append(Entry(bundleIdentifier: bid, name: bid, path: nil))
        }
        others.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        let q = query.trimmingCharacters(in: .whitespaces)
        func matches(_ e: Entry) -> Bool {
            q.isEmpty || e.name.localizedCaseInsensitiveContains(q) || e.bundleIdentifier.localizedCaseInsensitiveContains(q)
        }
        return Sections(recent: recentEntries.filter(matches), others: others.filter(matches))
    }

    /// 목록에 넣거나 뺀 결과 (순서 유지, 중복 없음).
    public static func toggled(_ list: [String], _ bundleIdentifier: String, on: Bool) -> [String] {
        if on {
            return list.contains(bundleIdentifier) ? list : list + [bundleIdentifier]
        }
        return list.filter { $0 != bundleIdentifier }
    }
}
