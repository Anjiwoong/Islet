import AppKit
import XCTest
@testable import IsletCore

@MainActor
final class HiddenMainMenuTests: XCTestCase {
    private final class Target: NSObject {
        var opened = 0
        @objc func openSettings() { opened += 1 }
    }

    private func allItems(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(allItems) ?? []) }
    }

    private func item(_ menu: NSMenu, key: String, modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem? {
        allItems(menu).first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
    }

    private func keyDown(_ key: String, modifiers: NSEvent.ModifierFlags = .command) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)!
    }

    func testStandardShortcuts() {
        let menu = HiddenMainMenu(settingsTarget: nil, settingsAction: #selector(Target.openSettings))
        XCTAssertEqual(item(menu, key: "w")?.action, #selector(NSWindow.performClose(_:)))
        XCTAssertEqual(item(menu, key: ",")?.action, #selector(Target.openSettings))
        XCTAssertEqual(item(menu, key: "c")?.action, #selector(NSText.copy(_:)))
        XCTAssertEqual(item(menu, key: "v")?.action, #selector(NSText.paste(_:)))
        XCTAssertEqual(item(menu, key: "x")?.action, #selector(NSText.cut(_:)))
        XCTAssertEqual(item(menu, key: "a")?.action, #selector(NSText.selectAll(_:)))
        XCTAssertEqual(item(menu, key: "z")?.action, Selector(("undo:")))
        XCTAssertEqual(item(menu, key: "z", modifiers: [.command, .shift])?.action, Selector(("redo:")))
        // ⌘Q 로 상주 앱이 꺼지지 않게: 종료 단축키는 두지 않는다.
        XCTAssertNil(item(menu, key: "q"))
        XCTAssertFalse(allItems(menu).contains { $0.action == #selector(NSApplication.terminate(_:)) })
    }

    func testRespondsOnlyWhileActive() {
        _ = NSApplication.shared
        let target = Target()
        let menu = HiddenMainMenu(settingsTarget: target, settingsAction: #selector(Target.openSettings))
        menu.isAppActive = { false }
        XCTAssertFalse(menu.performKeyEquivalent(with: keyDown(",")))
        XCTAssertEqual(target.opened, 0)
        menu.isAppActive = { true }
        XCTAssertTrue(menu.performKeyEquivalent(with: keyDown(",")))
        XCTAssertEqual(target.opened, 1)
    }
}
