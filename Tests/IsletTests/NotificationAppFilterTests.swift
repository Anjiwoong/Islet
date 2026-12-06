import XCTest
import IsletCore
@testable import Island

@MainActor
final class NotificationAppFilterTests: XCTestCase {
    private let chat = "com.example.chat"
    private let mail = "com.example.mail"

    func testAllModeUsesExcludedList() {
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: chat, mode: .all, excluded: [], allowed: []))
        XCTAssertFalse(NotificationAppFilter.allows(bundleIdentifier: chat, mode: .all, excluded: [chat], allowed: []))
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: mail, mode: .all, excluded: [chat], allowed: []))
        // 허용 목록은 '모든 앱' 에서 쓰지 않는다.
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: mail, mode: .all, excluded: [], allowed: [chat]))
        // 보낸 앱을 모르면 보여 준다 (예전 동작 그대로).
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: nil, mode: .all, excluded: [chat], allowed: []))
    }

    func testSelectedModeUsesAllowedList() {
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: chat, mode: .selected, excluded: [], allowed: [chat]))
        XCTAssertFalse(NotificationAppFilter.allows(bundleIdentifier: mail, mode: .selected, excluded: [], allowed: [chat]))
        // 제외 목록은 '고른 앱만' 에서 쓰지 않는다.
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: chat, mode: .selected, excluded: [chat], allowed: [chat]))
        // 보낸 앱을 모르면 띄우지 않는다.
        XCTAssertFalse(NotificationAppFilter.allows(bundleIdentifier: nil, mode: .selected, excluded: [], allowed: [chat]))
        // 빈 허용 목록이면 아무것도 띄우지 않는다.
        XCTAssertFalse(NotificationAppFilter.allows(bundleIdentifier: chat, mode: .selected, excluded: [], allowed: []))
    }

    func testBlocksEverythingOnlyForEmptyAllowList() {
        var values = IslandSettings.Values()
        XCTAssertFalse(NotificationAppFilter.blocksEverything(values))
        values.notificationAppFilter = .selected
        XCTAssertTrue(NotificationAppFilter.blocksEverything(values))
        values.allowedNotificationApps = [chat]
        XCTAssertFalse(NotificationAppFilter.blocksEverything(values))
        XCTAssertTrue(NotificationAppFilter.allows(bundleIdentifier: chat, settings: values))
        XCTAssertFalse(NotificationAppFilter.allows(bundleIdentifier: mail, settings: values))
    }

    func testOldSettingsWithoutFilterKeysKeepExcludedListAndAllMode() throws {
        // 알림 받을 앱 방식·허용 목록이 없던 예전 저장값: 제외 목록과 나머지 설정이 그대로 남아야 한다.
        let old = #"{"screenOverrides":{"ABC":true},"layoutVersion":3,"showAppNotifications":true,"excludedNotificationApps":["com.example.chat"],"notificationSeconds":7}"#
        let suite = "IsletTests.NotificationFilterOld.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(old.utf8), forKey: "island.settings")
        let settings = IslandSettings(defaults: defaults)
        XCTAssertEqual(settings.values.notificationAppFilter, .all)
        XCTAssertEqual(settings.values.excludedNotificationApps, [chat])
        XCTAssertEqual(settings.values.allowedNotificationApps, [])
        XCTAssertEqual(settings.values.notificationSeconds, 7)
        XCTAssertEqual(settings.values.screenOverrides, ["ABC": true])
        XCTAssertFalse(NotificationAppFilter.allows(bundleIdentifier: chat, settings: settings.values))
    }

    func testUnknownFilterModeFallsBackToAll() throws {
        let json = #"{"layoutVersion":3,"notificationAppFilter":"someFutureMode","allowedNotificationApps":["com.example.chat"],"excludedNotificationApps":["com.example.mail"]}"#
        let values = try JSONDecoder().decode(IslandSettings.Values.self, from: Data(json.utf8))
        XCTAssertEqual(values.notificationAppFilter, .all)
        XCTAssertEqual(values.allowedNotificationApps, [chat])
        XCTAssertEqual(values.excludedNotificationApps, [mail])
    }

    func testFilterSettingsRoundTrip() throws {
        let suite = "IsletTests.NotificationFilterSave.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = IslandSettings(defaults: defaults)
        settings.values.notificationAppFilter = .selected
        settings.values.allowedNotificationApps = [chat]
        settings.values.excludedNotificationApps = [mail]
        let reloaded = IslandSettings(defaults: defaults)
        XCTAssertEqual(reloaded.values.notificationAppFilter, .selected)
        XCTAssertEqual(reloaded.values.allowedNotificationApps, [chat])
        XCTAssertEqual(reloaded.values.excludedNotificationApps, [mail])
    }

    func testPickerPutsRecentSendersFirstAndSortsOthers() {
        let installed = [
            InstalledApp(path: "/Applications/Zeta.app", name: "Zeta", bundleIdentifier: "com.example.zeta"),
            InstalledApp(path: "/Applications/Mail.app", name: "메일", bundleIdentifier: mail),
            InstalledApp(path: "/Applications/Chat.app", name: "Chat", bundleIdentifier: chat),
            InstalledApp(path: "/Applications/Alpha.app", name: "Alpha", bundleIdentifier: "com.example.alpha"),
            InstalledApp(path: "/Applications/NoID.app", name: "NoID", bundleIdentifier: nil),
            InstalledApp(path: "/Applications/Islet.app", name: "Islet", bundleIdentifier: "com.islet.app"),
        ]
        let now = Date()
        let recent = [
            NotificationInbox.Item(appName: "Chat", appBundleIdentifier: chat, title: "a", subtitle: nil, body: nil, date: now.addingTimeInterval(-60)),
            NotificationInbox.Item(appName: "메일", appBundleIdentifier: mail, title: "b", subtitle: nil, body: nil, date: now),
            NotificationInbox.Item(appName: "Chat", appBundleIdentifier: chat, title: "c", subtitle: nil, body: nil, date: now.addingTimeInterval(-10)),
            NotificationInbox.Item(appName: "알 수 없음", appBundleIdentifier: nil, title: "d", subtitle: nil, body: nil, date: now),
            NotificationInbox.Item(appName: "지운 앱", appBundleIdentifier: "com.example.gone", title: "e", subtitle: nil, body: nil, date: now.addingTimeInterval(-120)),
        ]
        let s = NotificationAppPicker.sections(installed: installed, recent: recent, listed: ["com.example.old"], query: "",
                                               hidden: ["com.islet.app"])
        XCTAssertEqual(s.recent.map(\.bundleIdentifier), [mail, chat, "com.example.gone"])
        XCTAssertEqual(s.recent.first?.path, "/Applications/Mail.app")
        XCTAssertEqual(s.recent.last?.name, "지운 앱")
        XCTAssertNil(s.recent.last?.path)
        // 최근 묶음에 든 앱은 아래에 다시 나오지 않고, 번들 ID 없는 앱·숨긴 앱은 빠지며, 설치 안 된 목록 앱은 남는다.
        XCTAssertEqual(s.others.map(\.name), ["Alpha", "com.example.old", "Zeta"])
    }

    func testPickerSearchFiltersBothSections() {
        let installed = [
            InstalledApp(path: "/Applications/Chat.app", name: "Chat", bundleIdentifier: chat),
            InstalledApp(path: "/Applications/Mail.app", name: "메일", bundleIdentifier: mail),
        ]
        let recent = [NotificationInbox.Item(appName: "Chat", appBundleIdentifier: chat, title: "a", subtitle: nil, body: nil)]
        var s = NotificationAppPicker.sections(installed: installed, recent: recent, listed: [], query: "메일")
        XCTAssertEqual(s.recent, [])
        XCTAssertEqual(s.others.map(\.bundleIdentifier), [mail])
        s = NotificationAppPicker.sections(installed: installed, recent: recent, listed: [], query: " example.chat ")
        XCTAssertEqual(s.recent.map(\.bundleIdentifier), [chat])
        XCTAssertEqual(s.others, [])
    }

    func testToggledKeepsOrderWithoutDuplicates() {
        XCTAssertEqual(NotificationAppPicker.toggled([chat], mail, on: true), [chat, mail])
        XCTAssertEqual(NotificationAppPicker.toggled([chat, mail], chat, on: true), [chat, mail])
        XCTAssertEqual(NotificationAppPicker.toggled([chat, mail], chat, on: false), [mail])
        XCTAssertEqual(NotificationAppPicker.toggled([mail], chat, on: false), [mail])
    }
}
