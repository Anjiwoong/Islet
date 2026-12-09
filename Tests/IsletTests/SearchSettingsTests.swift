import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Search


@MainActor
final class SearchSettingsTests: XCTestCase {
    private let suite = "IsletTests.search.\(UUID().uuidString)"

    override func tearDown() async throws {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    func testDefaultsAndPersistence() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let settings = SearchSettings(defaults: defaults)
        XCTAssertEqual(settings.values.hotKey, KeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey)))
        XCTAssertEqual(settings.values.hotKey?.displayString, "⌥Space")
        XCTAssertEqual(settings.fallbackKeyword?.keyword, "g")
        settings.values.hotKey = nil
        settings.values.takeover = .init(originalEntry: Data([1, 2]), previousHotKey: SearchSettings.defaultHotKey,
                                         movedHotKey: SearchSettings.defaultHotKey)
        let reloaded = SearchSettings(defaults: defaults)
        XCTAssertNil(reloaded.values.hotKey) // 지운 단축키는 기본값으로 되살아나지 않는다
        XCTAssertEqual(reloaded.values.takeover?.originalEntry, Data([1, 2]))
        XCTAssertEqual(reloaded.values.takeover?.movedHotKey, SearchSettings.defaultHotKey)
    }

    func testOldSavedValuesKeepNewDefaults() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(Data(#"{"enabled":false}"#.utf8), forKey: "search.v1")
        let settings = SearchSettings(defaults: defaults)
        XCTAssertFalse(settings.values.enabled)
        XCTAssertEqual(settings.values.hotKey, SearchSettings.defaultHotKey)
        XCTAssertEqual(settings.values.webKeywords.count, WebKeyword.defaults.count)
        XCTAssertTrue(settings.values.learning)
    }

    func testCommandSpaceNotFlaggedAsCommonAppShortcut() {
        // ⌘Space 는 시스템 단축키 목록에서만 본다: 시스템 검색을 끈 뒤에는 경고하지 않는다.
        let combo = SystemSearchShortcut.commandSpace
        XCTAssertNil(ShortcutConflicts.warning(for: combo, isletOwners: [], systemShortcuts: []))
        XCTAssertNotNil(ShortcutConflicts.warning(for: combo, isletOwners: [], systemShortcuts: [combo]))
    }
}
