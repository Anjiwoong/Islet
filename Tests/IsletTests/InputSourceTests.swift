import XCTest
@testable import InputSource

@MainActor
final class InputSourceStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "IsletTests.InputSource.\(UUID().uuidString)"
    private let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    private let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
    private let korean = "com.apple.inputmethod.Korean.2SetKorean"
    private let abc = "com.apple.keylayout.ABC"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testRulesAndEnhancedModePersist() {
        let store = InputSourceStore(defaults: defaults)
        store.add(appURL: calculator)
        store.setInputSource(korean, for: store.rules[0].id)
        store.enhancedMode = true

        let reloaded = InputSourceStore(defaults: defaults)
        XCTAssertEqual(reloaded.rules, store.rules)
        XCTAssertEqual(reloaded.rules.first?.bundleIdentifier, "com.apple.calculator")
        XCTAssertTrue(reloaded.enhancedMode)
    }

    func testLookupByBundleIDAndPath() {
        let store = InputSourceStore(defaults: defaults)
        store.add(appURL: calculator)
        store.add(appURL: textEdit)
        store.setInputSource(korean, for: store.rules[0].id)
        store.setInputSource(abc, for: store.rules[1].id)

        XCTAssertEqual(store.inputSourceID(bundleIdentifier: "com.apple.calculator", appPath: nil), korean)
        XCTAssertEqual(store.inputSourceID(bundleIdentifier: "com.apple.TextEdit", appPath: "/elsewhere/TextEdit.app"), abc)
        XCTAssertEqual(store.inputSourceID(bundleIdentifier: nil, appPath: textEdit.path), abc)
        XCTAssertNil(store.inputSourceID(bundleIdentifier: "com.example.unknown", appPath: "/Applications/Unknown.app"))
    }

    func testUnassignedRuleLeavesInputSourceAlone() {
        let store = InputSourceStore(defaults: defaults)
        store.add(appURL: calculator)
        store.add(appURL: calculator) // 중복 무시
        XCTAssertEqual(store.rules.count, 1)
        XCTAssertNil(store.inputSourceID(bundleIdentifier: "com.apple.calculator", appPath: nil))

        store.setInputSource(korean, for: store.rules[0].id)
        store.setInputSource(nil, for: store.rules[0].id)
        XCTAssertNil(store.inputSourceID(bundleIdentifier: "com.apple.calculator", appPath: nil))

        store.remove(id: store.rules[0].id)
        XCTAssertTrue(InputSourceStore(defaults: defaults).rules.isEmpty)
    }

    func testCatalogListsEnabledSourcesIncludingCurrent() throws {
        let sources = InputSourceCatalog.available()
        XCTAssertFalse(sources.isEmpty)
        let current = try XCTUnwrap(InputSourceCatalog.currentID())
        XCTAssertTrue(sources.contains { $0.id == current }, "현재 입력기 \(current) 가 목록에 없음")
        // ABC 같은 라틴 레이아웃은 ASCII 가능, 한국어 입력 모드는 불가(= CJKV 우회책 대상).
        if let abcItem = sources.first(where: { $0.id == abc }) { XCTAssertTrue(abcItem.isASCIICapable) }
        if let koItem = sources.first(where: { $0.id == korean }) { XCTAssertFalse(koItem.isASCIICapable) }
    }
}
