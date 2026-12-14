import XCTest
@testable import IsletCore
@testable import Island

@MainActor
final class QuietModeTests: XCTestCase {
    private func makeManager(quiet: QuietMode, defaults: UserDefaults) -> IslandManager {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuietModeTests.\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return IslandManager(settings: IslandSettings(defaults: defaults), nowPlaying: NowPlayingCenter(), inbox: NotificationInbox(),
                             shelf: ShelfStore(directory: dir), screenshots: ScreenshotStore(defaults: nil),
                             downloads: DownloadsStore(defaults: nil), quiet: quiet)
    }

    private func event(_ kind: IsletEvent.Kind) -> IsletEvent {
        IsletEvent(kind: kind, symbol: "sparkles", title: "예시")
    }

    func testPersistsAcrossRestart() {
        let defaults = makeTestDefaults()
        let quiet = QuietMode(defaults: defaults)
        XCTAssertFalse(quiet.isOn) // 기본 꺼짐
        quiet.toggle()
        XCTAssertTrue(QuietMode(defaults: defaults).isOn)
        quiet.isOn = false
        XCTAssertFalse(QuietMode(defaults: defaults).isOn)
    }

    func testBlocksAutomaticShowsWhileOn() {
        let defaults = makeTestDefaults()
        let quiet = QuietMode(defaults: defaults)
        quiet.isOn = true
        let manager = makeManager(quiet: quiet, defaults: defaults)
        for kind in [IsletEvent.Kind.appNotification, .music, .power, .bluetooth, .download, .microphone, .inputSource] {
            XCTAssertFalse(manager.show(event(kind)), "\(kind) 는 방해금지 중 저절로 뜨면 안 됨")
            XCTAssertFalse(manager.canShowCached(kind))
        }
        // 사용자가 직접 누른 키·동작의 표시는 그대로.
        for kind in [IsletEvent.Kind.volume, .brightness, .color, .general, .keyboardClean, .screenshot] {
            XCTAssertTrue(manager.show(event(kind)), "\(kind) 는 방해금지 중에도 보여야 함")
        }
    }

    func testTurningOffRestoresNormalBehavior() {
        let defaults = makeTestDefaults()
        let quiet = QuietMode(defaults: defaults)
        let manager = makeManager(quiet: quiet, defaults: defaults)
        quiet.isOn = true
        XCTAssertFalse(manager.show(event(.appNotification)))
        XCTAssertFalse(manager.show(event(.music)))
        quiet.isOn = false
        XCTAssertTrue(manager.show(event(.appNotification)))
        XCTAssertTrue(manager.show(event(.music)))
    }

    func testRespectsPerKindSettingsIndependently() {
        let defaults = makeTestDefaults()
        let settings = IslandSettings(defaults: defaults)
        settings.setShows(false, .volume)
        XCTAssertFalse(IslandManager.accepts(event(.volume), settings: settings, quiet: false))
        XCTAssertTrue(IslandManager.accepts(event(.brightness), settings: settings, quiet: true))
        XCTAssertFalse(IslandManager.accepts(event(.appNotification), settings: settings, quiet: true))
    }

    func testNotificationsStillStackInInboxWhileQuiet() {
        let defaults = makeTestDefaults()
        let quiet = QuietMode(defaults: defaults)
        quiet.isOn = true
        let inbox = NotificationInbox()
        let item = NotificationInbox.Item(appName: "메신저", appBundleIdentifier: "com.example.chat",
                                          title: "새 메시지", subtitle: nil, body: "안녕하세요", bannerID: nil)
        // 노치는 뜨지 않지만 목록에는 조용히 쌓인다.
        XCTAssertFalse(QuietModePolicy.allowsShow(.appNotification, quiet: quiet.isOn))
        XCTAssertTrue(inbox.receive(item, frontmostBundleIdentifier: nil, behavior: .remove))
        XCTAssertEqual(inbox.items.count, 1)
        XCTAssertEqual(inbox.unreadCount, 1)
    }

    func testCollapsedNotchDoesNotWidenWhileQuiet() {
        let defaults = makeTestDefaults()
        let quiet = QuietMode(defaults: defaults)
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                      notch: CGSize(width: 185, height: 32), menuBarHeight: 32, placement: .overMenuBar)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuietModeTests.\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let model = IslandViewModel(geometry: geometry, nowPlaying: NowPlayingCenter(), shelf: ShelfStore(directory: dir))
        model.quiet = quiet
        model.inbox.add(NotificationInbox.Item(appName: "메일", appBundleIdentifier: "com.example.mail",
                                               title: "제목", subtitle: nil, body: nil, bannerID: nil))
        model.inbox.add(NotificationInbox.Item(appName: "메일", appBundleIdentifier: "com.example.mail",
                                               title: "제목 2", subtitle: nil, body: nil, bannerID: nil))
        XCTAssertEqual(model.unreadCount, 1, "같은 앱 알림 여러 건은 배지에 1로")
        XCTAssertTrue(model.hasCollapsedActivity)
        quiet.isOn = true
        XCTAssertFalse(model.hasCollapsedActivity)
        XCTAssertEqual(model.inbox.unreadCount, 2)
        quiet.isOn = false
        XCTAssertTrue(model.hasCollapsedActivity)
    }
}
