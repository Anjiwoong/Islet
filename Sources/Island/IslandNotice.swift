import AppKit
import SwiftUI
import IsletCore

/// 날개형 이벤트 표시: 왼쪽 날개 = 아이콘 + 짧은 라벨(보낸 이·앱·"볼륨"), 오른쪽 날개 = 본문 또는 값(막대).
/// 좌우는 각자 내용 크기대로(비대칭). 최대 폭을 넘으면 오른쪽 본문만 말줄임.
enum IslandNotice {
    struct Parts: Equatable {
        /// 왼쪽 날개 글 (nil = 아이콘만).
        var left: String?
        /// 오른쪽 날개 글.
        var right: String?
        /// 0...1 이면 오른쪽에 막대 + 백분율.
        var progress: Double?
    }

    static let labelFont = Font.system(size: 11.5, weight: .semibold)
    static let bodyFont = Font.system(size: 11.5)
    static let progressWidth: CGFloat = 64
    private static let labelNSFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    private static let bodyNSFont = NSFont.systemFont(ofSize: 11.5)

    /// 이벤트 → 좌우에 나눠 담을 내용 (순수 함수 — 테스트 대상).
    static func parts(for event: IsletEvent) -> Parts {
        if let progress = event.progress {
            // "볼륨 62%" → "볼륨", "전원 분리됨 — 배터리 사용 중" → "전원 분리됨"
            var label = event.title.components(separatedBy: " — ").first ?? event.title
            if let range = label.range(of: #"\s*\d+%$"#, options: .regularExpression) { label.removeSubrange(range) }
            return Parts(left: label.isEmpty ? nil : label, right: nil, progress: progress)
        }
        if let detail = event.detail, !detail.isEmpty {
            return Parts(left: event.title, right: detail, progress: nil)
        }
        return Parts(left: nil, right: event.title, progress: nil)
    }

    static func textWidth(_ text: String, label: Bool) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: label ? labelNSFont : bodyNSFont]).width.rounded(.up)
    }

    static func iconSize(collapsedHeight h: CGFloat) -> CGFloat { max(14, h - 10) }

    /// 왼쪽 날개 아이콘 폭: 스크린샷 썸네일은 가로로 넓게(1.6배), 나머지는 정사각형.
    static func iconWidth(for event: IsletEvent, size: CGFloat) -> CGFloat {
        event.imagePath != nil ? (size * 1.6).rounded() : size
    }

    /// 다른 앱 알림은 아래로 펼쳐지는 카드, 나머지(볼륨·입력기 등)는 노치 높이 그대로의 날개.
    static func mode(for event: IsletEvent, geometry: IslandGeometry, textScale: CGFloat = 1) -> IslandGeometry.Mode {
        if usesCard(event) {
            return .card(height: IslandNoticeLayout(event: event, geometry: geometry, scale: textScale).height)
        }
        return wingMode(for: event, collapsedHeight: geometry.collapsedHeight)
    }

    /// 카드로 보여 줄 이벤트인지 (다른 앱 알림).
    static func usesCard(_ event: IsletEvent) -> Bool { event.kind == .appNotification }

    static func wingMode(for event: IsletEvent, collapsedHeight h: CGFloat) -> IslandGeometry.Mode {
        let p = parts(for: event)
        let left = iconWidth(for: event, size: iconSize(collapsedHeight: h)) + (p.left.map { 6 + textWidth($0, label: true) } ?? 0)
        let right: CGFloat = p.progress != nil ? progressWidth + 6 + 26 : (p.right.map { textWidth($0, label: p.left == nil) } ?? 0)
        return .notification(left: IslandGeometry.leftWing(forContentWidth: left),
                             right: IslandGeometry.rightWing(forContentWidth: right))
    }
}

/// 번들 ID → 앱 아이콘 (작게 캐시).
@MainActor
enum IslandAppIcons {
    private static var cache: [String: NSImage] = [:]
    private static var names: [String: String] = [:]

    /// 번들 ID → 앱 표시 이름 (모르면 nil).
    static func name(for bundleIdentifier: String) -> String? {
        if let cached = names[bundleIdentifier] { return cached }
        let name = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.localizedName
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier).map(AppCatalog.displayName)
        if names.count > 64 { names.removeAll() }
        if let name { names[bundleIdentifier] = name }
        return name
    }

    static func icon(for bundleIdentifier: String) -> NSImage? {
        if let cached = cache[bundleIdentifier] { return cached }
        let icon = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first?.icon
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier).map { NSWorkspace.shared.icon(forFile: $0.path) }
        if cache.count > 64 { cache.removeAll() }
        cache[bundleIdentifier] = icon
        return icon
    }
}
