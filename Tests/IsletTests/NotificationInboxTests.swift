import XCTest
@testable import IsletCore
@testable import Island

@MainActor
final class NotificationInboxTests: XCTestCase {
    private func item(_ app: String, _ title: String, ago: TimeInterval = 0, banner: String? = nil) -> NotificationInbox.Item {
        .init(appName: app, appBundleIdentifier: "com.example.\(app)", title: title, subtitle: nil, body: "본문",
              date: Date().addingTimeInterval(-ago), bannerID: banner)
    }

    func testGroupsByAppNewestFirst() {
        let inbox = NotificationInbox()
        inbox.add(item("a", "1", ago: 30))
        inbox.add(item("b", "2", ago: 20))
        inbox.add(item("a", "3", ago: 10))
        let groups = inbox.groups
        XCTAssertEqual(groups.map(\.appName), ["a", "b"])
        XCTAssertEqual(groups[0].items.map(\.title), ["3", "1"])
        XCTAssertEqual(groups[0].unreadCount, 2)
    }

    func testUnreadAndMarkRead() {
        let inbox = NotificationInbox()
        inbox.add(item("a", "1"))
        inbox.add(item("b", "2"))
        XCTAssertEqual(inbox.unreadCount, 2)
        inbox.markRead(inbox.items[0].id)
        XCTAssertEqual(inbox.unreadCount, 1)
        inbox.markAllRead()
        XCTAssertEqual(inbox.unreadCount, 0)
    }

    func testRemoveSingleGroupAndAllCallsNativeDismissOnlyForBanners() {
        let inbox = NotificationInbox()
        var dismissed: [String] = []
        inbox.onDismissNative = { dismissed.append($0.bannerID ?? "-"); return true }
        inbox.add(item("a", "1", banner: "B1"))
        inbox.add(item("a", "2"))
        inbox.add(item("b", "3", banner: "B3"))
        inbox.add(item("c", "4", banner: "B4"))
        let one = inbox.items.first { $0.title == "4" }!
        XCTAssertTrue(inbox.remove(one.id))
        XCTAssertEqual(dismissed, ["B4"])
        XCTAssertEqual(inbox.removeGroup("com.example.a"), 1)
        XCTAssertEqual(inbox.items.map(\.title), ["3"])
        XCTAssertEqual(inbox.clear(), 1)
        XCTAssertTrue(inbox.items.isEmpty)
        XCTAssertEqual(dismissed, ["B4", "B1", "B3"])
    }

    func testRetentionDropsOldAndExtra() {
        let inbox = NotificationInbox(retention: .init(maxCount: 3, maxAge: 3600))
        inbox.add(item("a", "old", ago: 7200))
        XCTAssertTrue(inbox.items.isEmpty)
        for i in 0..<5 { inbox.add(item("a", "\(i)", ago: Double(10 - i))) }
        XCTAssertEqual(inbox.items.map(\.title), ["4", "3", "2"])
        inbox.retention = .init(maxCount: 1, maxAge: 3600)
        XCTAssertEqual(inbox.items.map(\.title), ["4"])
    }

    func testPersistsAcrossInstances() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("islet-inbox-\(UUID().uuidString)/inbox.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = NotificationInbox(fileURL: url)
        first.add(item("a", "안녕", banner: "X"))
        first.markAllRead()
        first.add(item("b", "새 알림"))
        let second = NotificationInbox(fileURL: url)
        XCTAssertEqual(second.items.map(\.title), ["새 알림", "안녕"])
        XCTAssertEqual(second.unreadCount, 1)
        XCTAssertEqual(second.items.last?.bannerID, "X")
    }

    func testInboxFileIsPrivateAndExcludedFromBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("islet-inbox-\(UUID().uuidString)")
        let url = folder.appendingPathComponent("inbox.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let inbox = NotificationInbox(fileURL: url)
        inbox.add(item("a", "인증 코드 123456"))
        let fm = FileManager.default
        XCTAssertEqual(try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testPruneWithoutNewArrivals() {
        let inbox = NotificationInbox(retention: .init(maxCount: 50, maxAge: 3600))
        inbox.add(item("a", "곧 만료", ago: 3000))
        XCTAssertEqual(inbox.items.count, 1)
        // 새 알림이 오지 않아도 정리 타이머가 부르는 prune 으로 지워진다.
        inbox.prune(now: Date().addingTimeInterval(1000))
        XCTAssertTrue(inbox.items.isEmpty)
    }

    func testCloseActionParsing() {
        let actions = ["AXPress", "Name:세부사항 보기\nTarget:0x0\nSelector:(null)", "Name:닫기\nTarget:0x0\nSelector:(null)"]
        XCTAssertEqual(NotificationMirror.closeAction(in: actions), actions[2])
        XCTAssertEqual(NotificationMirror.closeAction(in: ["AXPress", "Name:Close\nTarget:0x0"]), "Name:Close\nTarget:0x0")
        XCTAssertNil(NotificationMirror.closeAction(in: ["AXPress", "Name:보기\nTarget:0x0"]))
    }

    func testSettingsDecodeRetentionDefaults() throws {
        let data = Data(#"{"layoutVersion":3}"#.utf8)
        let values = try JSONDecoder().decode(IslandSettings.Values.self, from: data)
        XCTAssertEqual(values.notificationKeepCount, 50)
        XCTAssertEqual(values.notificationKeepDays, 3)
        XCTAssertTrue(values.showUnreadBadge)
        XCTAssertEqual(values.notificationRetention.maxAge, 3 * 86_400)
    }

    // MARK: 배지 숫자 = 안 읽은 알림이 있는 앱 수

    func testSameAppManyNotificationsCountAsOneApp() {
        let inbox = NotificationInbox()
        for n in 1...5 { inbox.add(item("chat", "\(n)")) }
        XCTAssertEqual(inbox.unreadCount, 5)
        XCTAssertEqual(inbox.unreadAppCount, 1)
    }

    func testTwoAppsCountAsTwo() {
        let inbox = NotificationInbox()
        inbox.add(item("chat", "1"))
        inbox.add(item("chat", "2"))
        inbox.add(item("chat", "3"))
        inbox.add(item("work", "4"))
        XCTAssertEqual(inbox.unreadAppCount, 2)
    }

    func testAppCountDropsWhenOneAppIsCleared() {
        let inbox = NotificationInbox()
        inbox.add(item("chat", "1"))
        inbox.add(item("chat", "2"))
        inbox.add(item("work", "3"))
        XCTAssertEqual(inbox.unreadAppCount, 2)
        // 앱을 열면 그 앱 알림이 사라진다 (기본 동작).
        inbox.appWasSeen(bundleIdentifier: "com.example.chat", behavior: .remove)
        XCTAssertEqual(inbox.unreadAppCount, 1)
        // 묶음 지우기로 정리해도 줄어든다.
        inbox.removeGroup("com.example.work")
        XCTAssertEqual(inbox.unreadAppCount, 0)
    }

    func testAppCountDropsWhenOneAppIsMarkedRead() {
        let inbox = NotificationInbox()
        inbox.add(item("chat", "1"))
        inbox.add(item("chat", "2"))
        inbox.add(item("work", "3"))
        inbox.appWasSeen(bundleIdentifier: "com.example.chat", behavior: .markRead)
        XCTAssertEqual(inbox.items.count, 3)
        XCTAssertEqual(inbox.unreadAppCount, 1)
        // 한 앱에서 일부만 읽어도 남은 안 읽은 알림이 있으면 그 앱은 계속 센다.
        inbox.add(item("chat", "4"))
        inbox.add(item("chat", "5"))
        inbox.markRead(inbox.items[0].id)
        XCTAssertEqual(inbox.unreadAppCount, 2)
    }

    func testNotificationsWithoutBundleIDEachCountAsOneApp() {
        let inbox = NotificationInbox()
        let unknown = { (t: String) in
            NotificationInbox.Item(appName: "알 수 없음", appBundleIdentifier: nil, title: t, subtitle: nil, body: nil)
        }
        inbox.add(unknown("1"))
        inbox.add(unknown("2"))
        inbox.add(item("chat", "3"))
        inbox.add(item("chat", "4"))
        XCTAssertEqual(inbox.unreadAppCount, 3)
    }
}

@MainActor
final class NotificationSeenTests: XCTestCase {
    private func inbox() -> NotificationInbox {
        let inbox = NotificationInbox()
        inbox.add(.init(appName: "a", appBundleIdentifier: "com.example.a", title: "1", subtitle: nil, body: nil, bannerID: "B1"))
        inbox.add(.init(appName: "a", appBundleIdentifier: "com.example.a", title: "2", subtitle: nil, body: nil))
        inbox.add(.init(appName: "b", appBundleIdentifier: "com.example.b", title: "3", subtitle: nil, body: nil))
        return inbox
    }

    func testRemoveOnlyThatAppWithoutTouchingBanners() {
        let inbox = inbox()
        var dismissed = 0
        inbox.onDismissNative = { _ in dismissed += 1; return true }
        XCTAssertTrue(inbox.hasItems(from: "com.example.a"))
        XCTAssertEqual(inbox.appWasSeen(bundleIdentifier: "com.example.a", behavior: .remove), 2)
        XCTAssertEqual(inbox.items.map(\.title), ["3"])
        XCTAssertEqual(dismissed, 0)
        XCTAssertEqual(inbox.appWasSeen(bundleIdentifier: "com.example.zzz", behavior: .remove), 0)
    }

    func testMarkReadKeepsItemsButClearsBadgeCount() {
        let inbox = inbox()
        XCTAssertEqual(inbox.unreadCount, 3)
        XCTAssertEqual(inbox.appWasSeen(bundleIdentifier: "com.example.a", behavior: .markRead), 2)
        XCTAssertEqual(inbox.items.count, 3)
        XCTAssertEqual(inbox.unreadCount, 1)
        XCTAssertEqual(inbox.appWasSeen(bundleIdentifier: "com.example.a", behavior: .markRead), 0)
        XCTAssertEqual(inbox.appWasSeen(bundleIdentifier: "com.example.b", behavior: .keep), 0)
        XCTAssertEqual(inbox.unreadCount, 1)
    }

    private func incoming(_ app: String, _ title: String) -> NotificationInbox.Item {
        .init(appName: app, appBundleIdentifier: "com.example.\(app)", title: title, subtitle: nil, body: nil)
    }

    func testFocusedAppNotificationIsNotStacked() {
        let inbox = NotificationInbox()
        XCTAssertFalse(inbox.receive(incoming("a", "1"), frontmostBundleIdentifier: "com.example.a", behavior: .remove))
        XCTAssertTrue(inbox.items.isEmpty)
        XCTAssertEqual(inbox.unreadCount, 0)
        XCTAssertNil(inbox.lastArrival)
    }

    func testOtherAppNotificationStaysWhileAnotherAppIsFocused() {
        let inbox = NotificationInbox()
        XCTAssertTrue(inbox.receive(incoming("b", "1"), frontmostBundleIdentifier: "com.example.a", behavior: .remove))
        XCTAssertFalse(inbox.receive(incoming("a", "2"), frontmostBundleIdentifier: "com.example.a", behavior: .remove))
        XCTAssertEqual(inbox.items.map(\.title), ["1"])
        XCTAssertEqual(inbox.unreadCount, 1)
    }

    func testUnknownAppNotificationIsAlwaysStacked() {
        let inbox = NotificationInbox()
        let item = NotificationInbox.Item(appName: "?", appBundleIdentifier: nil, title: "1", subtitle: nil, body: nil)
        XCTAssertTrue(inbox.receive(item, frontmostBundleIdentifier: nil, behavior: .remove))
        XCTAssertEqual(inbox.unreadCount, 1)
    }

    func testFocusedAppNotificationFollowsSeenSetting() {
        let inbox = NotificationInbox()
        XCTAssertTrue(inbox.receive(incoming("a", "read"), frontmostBundleIdentifier: "com.example.a", behavior: .markRead))
        XCTAssertTrue(inbox.receive(incoming("a", "kept"), frontmostBundleIdentifier: "com.example.a", behavior: .keep))
        XCTAssertEqual(inbox.items.map(\.title), ["kept", "read"])
        XCTAssertEqual(inbox.unreadCount, 1)
    }

    func testFocusingAppRemovesOnlyItsStackedNotifications() {
        let inbox = NotificationInbox()
        inbox.receive(incoming("a", "1"), frontmostBundleIdentifier: "com.example.z", behavior: .remove)
        inbox.receive(incoming("b", "2"), frontmostBundleIdentifier: "com.example.z", behavior: .remove)
        inbox.receive(incoming("a", "3"), frontmostBundleIdentifier: "com.example.z", behavior: .remove)
        XCTAssertEqual(inbox.unreadCount, 3)
        // 사용자가 a 를 앞으로 가져옴
        XCTAssertEqual(inbox.appWasSeen(bundleIdentifier: "com.example.a", behavior: .remove), 2)
        XCTAssertEqual(inbox.items.map(\.title), ["2"])
        XCTAssertEqual(inbox.unreadCount, 1)
    }

    func testSettingDefaultsToRemove() throws {
        let values = try JSONDecoder().decode(IslandSettings.Values.self, from: Data(#"{"layoutVersion":3}"#.utf8))
        XCTAssertEqual(values.seenBehavior, .remove)
    }
}
