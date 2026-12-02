import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Launcher

@MainActor
final class LauncherStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "IsletTests.\(UUID().uuidString)"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private let cmdT = KeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: UInt32(cmdKey | optionKey))

    func testBindingsPersistAcrossInstances() {
        let store = LauncherStore(defaults: defaults)
        store.add(appURL: URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        store.setCombo(cmdT, for: store.bindings[0].id)

        let reloaded = LauncherStore(defaults: defaults)
        XCTAssertEqual(reloaded.bindings, store.bindings)
        XCTAssertEqual(reloaded.bindings.first?.combo, cmdT)
        XCTAssertEqual(reloaded.bindings.first?.bundleIdentifier, "com.apple.calculator")
    }

    func testDuplicateAppIsIgnored() {
        let store = LauncherStore(defaults: defaults)
        let url = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        store.add(appURL: url)
        store.add(appURL: url)
        XCTAssertEqual(store.bindings.count, 1)
    }

    func testAssigningSameComboMovesIt() {
        let store = LauncherStore(defaults: defaults)
        store.add(appURL: URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        store.add(appURL: URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        store.setCombo(cmdT, for: store.bindings[0].id)
        store.setCombo(cmdT, for: store.bindings[1].id)
        XCTAssertNil(store.bindings[0].combo)
        XCTAssertEqual(store.bindings[1].combo, cmdT)
    }

    func testDisplayString() {
        XCTAssertEqual(cmdT.displayString, "⌥⌘T")
        let f5 = KeyCombo(keyCode: UInt32(kVK_F5), carbonModifiers: UInt32(controlKey | shiftKey))
        XCTAssertEqual(f5.displayString, "⌃⇧F5")
    }
}
