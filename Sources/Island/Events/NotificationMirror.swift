import AppKit
import ApplicationServices
import IsletCore

/// 다른 앱 알림(카카오톡·Slack·메시지 등)을 아일랜드로 옮겨 보여 주기.
///
/// macOS 는 다른 앱 알림을 가로채는 공개 API 가 없으므로, 손쉬운 사용 API 로 알림 센터 UI 프로세스
/// (com.apple.notificationcenterui)의 창 생성·레이아웃 변경을 관찰하고, 화면에 뜬 배너
/// (AXSubrole = AXNotificationCenterBanner / Alert)의 제목·부제목·본문 텍스트를 읽는다.
/// 알림 데이터베이스는 읽지 않는다(전체 디스크 접근 불필요). macOS 26·27 에서 확인.
///
/// '시스템 배너 숨기기'를 켜면 배너가 들어 있는 알림 센터 창을 화면 밖으로 옮겼다가, 배너가 모두 사라지거나
/// 사용자가 알림 센터를 열면 원래 자리로 되돌린다.
@MainActor
final class NotificationMirror {
    struct Banner: Equatable, Sendable {
        /// 배너의 AXIdentifier (알림마다 고유한 UUID). 없으면 내용으로 만든 키.
        let id: String
        let appName: String?
        let title: String
        let subtitle: String?
        let body: String?
        /// 배너 접근성 설명 (앱 이름을 찾는 데 쓴다).
        let summary: String?
    }

    /// 새 배너가 나타났을 때 (메인 스레드).
    var onBanner: ((Banner) -> Void)?
    /// 이 배너를 아일랜드가 대신 보여 줬는지 (true 면 시스템 배너 숨기기 대상).
    var shouldHideNative: ((Banner) -> Bool)?

    private(set) var isRunning = false
    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var pid: pid_t?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var seen: [String: Date] = [:]
    private var pendingScan = false
    /// 화면 밖으로 옮긴 창 → 원래 위치.
    private var movedWindows: [(window: AXUIElement, origin: CGPoint)] = []
    private var lastBannerElements: [String: AXUIElement] = [:]

    static let bannerSubroles: Set<String> = ["AXNotificationCenterBanner", "AXNotificationCenterAlert"]
    static let notificationCenterBundleID = "com.apple.notificationcenterui"

    func start() {
        guard !isRunning else { return }
        isRunning = true
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.attach() }
            })
        }
        attach()
    }

    func stop() {
        isRunning = false
        restoreNative()
        detach()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
    }

    /// 손쉬운 사용 권한이 새로 생겼을 때 다시 붙는다.
    func retryIfNeeded() {
        if isRunning && observer == nil { attach() }
    }

    // MARK: 연결

    private func attach() {
        guard isRunning, AXIsProcessTrusted() else { return }
        let next = NSRunningApplication.runningApplications(withBundleIdentifier: Self.notificationCenterBundleID).first?.processIdentifier
        guard next != pid || observer == nil else { return }
        detach()
        guard let next else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, name, context in
            guard let context else { return }
            let mirror = Unmanaged<NotificationMirror>.fromOpaque(context).takeUnretainedValue()
            let notification = name as String
            DispatchQueue.main.async {
                MainActor.assumeIsolated { mirror.axEvent(notification) }
            }
        }
        guard AXObserverCreate(next, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(next)
        AXUIElementSetMessagingTimeout(app, 0.25)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var attached = false
        for name in [kAXWindowCreatedNotification, kAXLayoutChangedNotification, kAXFocusedWindowChangedNotification,
                     kAXUIElementDestroyedNotification] {
            if AXObserverAddNotification(created, app, name as CFString, context) == .success { attached = true }
        }
        guard attached else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        appElement = app
        pid = next
        IsletLog.notifications.info("알림 센터(pid \(next))에 연결")
        // 붙는 순간 이미 떠 있던 것은 새 알림이 아니다.
        for banner in readBanners().map(\.banner) { seen[banner.id] = Date() }
    }

    private func detach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        appElement = nil
        pid = nil
        lastBannerElements.removeAll()
    }

    private func axEvent(_ name: String) {
        if name == kAXFocusedWindowChangedNotification as String, centerIsOpen() {
            // 사용자가 알림 센터를 열었다: 숨겨 둔 창을 돌려놓는다.
            restoreNative()
        }
        if name == kAXWindowCreatedNotification as String {
            scan()
            // 배너 내용은 조금 뒤에 채워지기도 한다.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.scan() }
        } else {
            scheduleScan()
        }
    }

    private func scheduleScan() {
        guard !pendingScan else { return }
        pendingScan = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.pendingScan = false
            self?.scan()
        }
    }

    // MARK: 읽기

    private func scan() {
        guard isRunning, appElement != nil else { return }
        let found = readBanners()
        lastBannerElements = Dictionary(found.map { ($0.banner.id, $0.element) }, uniquingKeysWith: { a, _ in a })
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value) < 15 * 60 }
        // 알림 센터 패널이 열려 있으면 목록 항목이 보이는 것이지 새로 온 알림이 아니다.
        let centerOpen = centerIsOpen()
        var hide: [AXUIElement] = []
        for (banner, _, window) in found {
            if seen[banner.id] == nil {
                seen[banner.id] = now
                if !centerOpen { onBanner?(banner) }
            }
            if !centerOpen, shouldHideNative?(banner) == true, let window { hide.append(window) }
        }
        if !hide.isEmpty {
            hide.forEach(moveAway)
        } else if found.isEmpty || centerOpen {
            restoreNative()
        }
    }

    private func centerIsOpen() -> Bool {
        guard let appElement else { return false }
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value) == .success && value != nil
    }

    private func readBanners() -> [(banner: Banner, element: AXUIElement, window: AXUIElement?)] {
        guard let appElement else { return [] }
        var result: [(Banner, AXUIElement, AXUIElement?)] = []
        for window in Self.children(appElement, kAXWindowsAttribute) {
            var budget = 400
            Self.findBanners(in: window, depth: 0, budget: &budget) { element in
                if let banner = Self.banner(from: element) { result.append((banner, element, window)) }
            }
        }
        return result
    }

    private static func findBanners(in element: AXUIElement, depth: Int, budget: inout Int, _ found: (AXUIElement) -> Void) {
        guard depth <= 8, budget > 0 else { return }
        budget -= 1
        if let subrole = string(element, kAXSubroleAttribute), bannerSubroles.contains(subrole) {
            found(element)
            return
        }
        // 위젯 창은 건너뛴다.
        if let identifier = string(element, kAXIdentifierAttribute), identifier.hasPrefix("widget") { return }
        for child in children(element, kAXChildrenAttribute) {
            findBanners(in: child, depth: depth + 1, budget: &budget, found)
        }
    }

    /// 배너 한 장 → 텍스트. 텍스트 식별자: header(앱 이름), title, subtitle, body.
    static func banner(from element: AXUIElement) -> Banner? {
        var texts: [(id: String, value: String)] = []
        var budget = 60
        func walk(_ node: AXUIElement, _ depth: Int) {
            guard depth <= 6, budget > 0 else { return }
            budget -= 1
            if string(node, kAXRoleAttribute) == kAXStaticTextRole as String, let value = string(node, kAXValueAttribute) {
                texts.append((string(node, kAXIdentifierAttribute) ?? "", value))
            }
            for child in children(node, kAXChildrenAttribute) { walk(child, depth + 1) }
        }
        walk(element, 0)
        return makeBanner(identifier: string(element, kAXIdentifierAttribute),
                          summary: string(element, kAXDescriptionAttribute), texts: texts)
    }

    /// 순수 해석 (테스트 대상): 식별자가 붙은 텍스트들 → 배너.
    nonisolated static func makeBanner(identifier: String?, summary: String?, texts: [(id: String, value: String)]) -> Banner? {
        func value(_ id: String) -> String? {
            texts.first { $0.id == id }?.value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let unlabeled = texts.filter { $0.id.isEmpty }.map(\.value)
        let title = value("title") ?? unlabeled.first
        guard let title, !title.isEmpty else { return nil }
        let subtitle = value("subtitle")
        let body = value("body") ?? (unlabeled.count > 1 ? unlabeled.dropFirst().joined(separator: " ") : nil)
        let key = identifier.flatMap { $0.isEmpty ? nil : $0 }
            ?? [value("header") ?? "", title, subtitle ?? "", body ?? ""].joined(separator: "\u{1F}")
        return Banner(id: key, appName: value("header"), title: title, subtitle: subtitle, body: body, summary: summary)
    }

    // MARK: 열기 · 숨기기

    /// 배너를 누른 것처럼 연다 (그 대화·메일로 바로). 배너가 이미 사라졌으면 false.
    func press(bannerID: String) -> Bool {
        guard let element = lastBannerElements[bannerID] else { return false }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    /// 배너가 아직 떠 있으면 배너의 '닫기' 동작으로 알림 센터에서도 지운다. 이미 사라졌으면 false
    /// (알림 센터 목록으로 들어간 알림은 알림 센터를 열기 전에는 손쉬운 사용으로 보이지 않는다).
    func close(bannerID: String) -> Bool {
        guard let element = lastBannerElements[bannerID] else { return false }
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success, let actions = names as? [String],
              let action = Self.closeAction(in: actions) else { return false }
        let ok = AXUIElementPerformAction(element, action as CFString) == .success
        if ok { lastBannerElements[bannerID] = nil }
        return ok
    }

    /// 배너 동작 목록에서 '닫기'(Close) 사용자 정의 동작 찾기 (순수 — 테스트 대상).
    nonisolated static func closeAction(in actions: [String]) -> String? {
        let names = ["닫기", "Close", "지우기", "Clear"]
        return actions.first { action in
            guard action.hasPrefix("Name:") else { return false }
            let name = action.dropFirst(5).split(separator: "\n").first.map(String.init) ?? ""
            return names.contains { name.caseInsensitiveCompare($0) == .orderedSame }
        }
    }

    private func moveAway(_ window: AXUIElement) {
        guard !movedWindows.contains(where: { CFEqual($0.window, window) }) else { return }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return }
        var origin = CGPoint.zero
        AXValueGetValue(value as! AXValue, .cgPoint, &origin)
        var away = CGPoint(x: origin.x, y: -30_000)
        guard let target = AXValueCreate(.cgPoint, &away),
              AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, target) == .success else { return }
        movedWindows.append((window, origin))
    }

    /// 숨겨 둔 알림 센터 창을 원래 자리로.
    func restoreNative() {
        for (window, origin) in movedWindows {
            var point = origin
            if let value = AXValueCreate(.cgPoint, &point) {
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
            }
        }
        movedWindows.removeAll()
    }

    // MARK: AX 도우미

    private nonisolated static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private nonisolated static func children(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return (value as? [AXUIElement]) ?? []
    }
}

/// 배너의 앱 이름(머리글·접근성 설명·제목) → 번들 ID.
enum NotificationSourceResolver {
    struct App: Equatable, Sendable {
        let name: String
        let bundleIdentifier: String
    }

    /// 순수 해석 (테스트 대상). 머리글이 있으면 그 이름, 없으면 설명이 앱 이름으로 시작하는지(가장 긴 이름 우선),
    /// 그것도 없으면 제목이 앱 이름과 같은지로 찾는다.
    static func resolve(header: String?, summary: String?, title: String, among apps: [App]) -> App? {
        func normalized(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).lowercased() }
        if let header, let app = apps.first(where: { normalized($0.name) == normalized(header) }) { return app }
        if let summary {
            let s = normalized(summary)
            let matches = apps.filter { !$0.name.isEmpty && s.hasPrefix(normalized($0.name)) }
            if let best = matches.max(by: { $0.name.count < $1.name.count }) { return best }
        }
        return apps.first { normalized($0.name) == normalized(title) }
    }

    /// 실행 중인 앱 + 설치된 앱 목록.
    @MainActor
    static func candidates(installed: [InstalledApp]) -> [App] {
        let running = NSWorkspace.shared.runningApplications.compactMap { app -> App? in
            guard let name = app.localizedName, let bid = app.bundleIdentifier else { return nil }
            return App(name: name, bundleIdentifier: bid)
        }
        let more = installed.compactMap { app in app.bundleIdentifier.map { App(name: app.name, bundleIdentifier: $0) } }
        return running + more
    }
}
