import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Search


final class SystemSearchShortcutTests: XCTestCase {
    private let commandSpaceEntry: [String: Any] = [
        "enabled": true,
        "value": ["parameters": [32, 49, 1_048_576], "type": "standard"] as [String: Any],
    ]

    func testReadEntry() {
        XCTAssertTrue(SystemSearchShortcut.usesCommandSpace(commandSpaceEntry))
        // 항목이 없으면 시스템 기본값 (⌘Space 켜짐)
        XCTAssertTrue(SystemSearchShortcut.usesCommandSpace(nil))
        // 이미 다른 키 (⌥Space) 로 바꾸고 꺼 둔 상태
        let optionSpaceOff: [String: Any] = ["enabled": false, "value": ["parameters": [32, 49, 524_288], "type": "standard"] as [String: Any]]
        XCTAssertFalse(SystemSearchShortcut.isEnabled(optionSpaceOff))
        XCTAssertEqual(SystemSearchShortcut.combo(optionSpaceOff), KeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey)))
        XCTAssertFalse(SystemSearchShortcut.usesCommandSpace(optionSpaceOff))
        // NSNumber 로 저장된 값 (실제 plist 에서 읽은 꼴)
        let fromPlist: [String: Any] = ["enabled": NSNumber(value: 1), "value": ["parameters": [NSNumber(value: 32), NSNumber(value: 49), NSNumber(value: 1_048_576)]] as [String: Any]]
        XCTAssertTrue(SystemSearchShortcut.usesCommandSpace(fromPlist))
    }

    func testDisableKeepsOtherEntriesAndKey() {
        let other: [String: Any] = ["enabled": true]
        let hotkeys: [String: Any] = ["64": commandSpaceEntry, "65": other]
        let disabled = SystemSearchShortcut.disabling(hotkeys)
        let entry = SystemSearchShortcut.entry(in: disabled)
        XCTAssertFalse(SystemSearchShortcut.isEnabled(entry))
        XCTAssertEqual(SystemSearchShortcut.parameters(entry), [32, 49, 1_048_576])
        XCTAssertNotNil(disabled["65"])
        // 항목이 없던 경우에도 꺼진 항목을 만든다
        let fromEmpty = SystemSearchShortcut.entry(in: SystemSearchShortcut.disabling([:]))
        XCTAssertFalse(SystemSearchShortcut.isEnabled(fromEmpty))
        XCTAssertEqual(SystemSearchShortcut.parameters(fromEmpty), SystemSearchShortcut.defaultParameters)
    }

    func testRestoreOriginalOrDefault() {
        let customOriginal: [String: Any] = ["enabled": false, "value": ["parameters": [32, 49, 524_288], "type": "standard"] as [String: Any]]
        let disabled = SystemSearchShortcut.disabling(["64": customOriginal, "65": ["enabled": true]])
        // 보관한 원래 값으로 (이미 다른 값이던 경우)
        let archived = SystemSearchShortcut.archive(customOriginal)
        let restored = SystemSearchShortcut.restoring(disabled, original: SystemSearchShortcut.unarchive(archived))
        let entry = SystemSearchShortcut.entry(in: restored)
        XCTAssertFalse(SystemSearchShortcut.isEnabled(entry))
        XCTAssertEqual(SystemSearchShortcut.parameters(entry), [32, 49, 524_288])
        XCTAssertNotNil(restored["65"])
        // 원래 항목이 없었으면 항목을 지워 시스템 기본값으로
        let cleared = SystemSearchShortcut.restoring(disabled, original: nil)
        XCTAssertNil(cleared["64"])
        XCTAssertTrue(SystemSearchShortcut.usesCommandSpace(SystemSearchShortcut.entry(in: cleared)))
        XCTAssertNil(SystemSearchShortcut.archive(nil))
    }

    func testOtherShortcutsOnCommandSpace() {
        // ⌘Space 로 입력 소스를 바꾸는 Mac: 시스템 검색은 빼고 겹치는 켜진 단축키만
        let hotkeys: [String: Any] = [
            "60": commandSpaceEntry,
            "61": ["enabled": true, "value": ["parameters": [32, 49, 786_432], "type": "standard"] as [String: Any]],
            "64": commandSpaceEntry,
            "70": ["enabled": false, "value": ["parameters": [32, 49, 1_048_576], "type": "standard"] as [String: Any]],
            "80": ["enabled": true],
        ]
        XCTAssertEqual(SystemSearchShortcut.otherShortcuts(using: SystemSearchShortcut.commandSpace, in: hotkeys), ["이전 입력 소스 선택"])
        XCTAssertTrue(SystemSearchShortcut.otherShortcuts(using: SystemSearchShortcut.commandSpace, in: ["64": commandSpaceEntry]).isEmpty)
    }

    /// 시스템 검색이 ⌥Space, 입력 소스 전환이 ⌘Space 인 Mac.
    private var optionSpaceSearchMac: [String: Any] {
        [
            "60": commandSpaceEntry,
            "61": ["enabled": true, "value": ["parameters": [32, 49, 1_572_864], "type": "standard"] as [String: Any]],
            "64": ["enabled": true, "value": ["parameters": [32, 49, 524_288], "type": "standard"] as [String: Any]],
        ]
    }

    func testTakeoverMovesSystemSearchKeyAsIs() {
        let optionSpace = KeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey))
        let hotkeys = optionSpaceSearchMac
        // 기본값 ⌥Space 가 켜진 시스템 검색과 겹친다 → 경고 대상
        XCTAssertTrue(SystemSearchShortcut.systemSearchTakes(SearchSettings.defaultHotKey, in: hotkeys))
        XCTAssertFalse(SystemSearchShortcut.systemSearchTakes(SystemSearchShortcut.commandSpace, in: hotkeys))
        XCTAssertFalse(SystemSearchShortcut.systemSearchTakes(nil, in: hotkeys))

        let plan = SystemSearchShortcut.takeover(hotkeys)
        // ⌘Space 로 고정하지 않고 시스템 검색에 걸린 ⌥Space 를 그대로 넘긴다
        XCTAssertEqual(plan.combo, optionSpace)
        XCTAssertTrue(plan.wasEnabled)
        // 시스템 검색만 꺼지고 키는 그대로
        let search = SystemSearchShortcut.entry(in: plan.hotkeys)
        XCTAssertFalse(SystemSearchShortcut.isEnabled(search))
        XCTAssertEqual(SystemSearchShortcut.parameters(search), [32, 49, 524_288])
        XCTAssertFalse(SystemSearchShortcut.systemSearchTakes(optionSpace, in: plan.hotkeys))
        // 입력 소스 전환(60·61)과 ⌘Space 는 그대로
        XCTAssertEqual(plan.hotkeys["60"] as? NSDictionary, hotkeys["60"] as? NSDictionary)
        XCTAssertEqual(plan.hotkeys["61"] as? NSDictionary, hotkeys["61"] as? NSDictionary)
        // 넘길 ⌥Space 를 다른 시스템 단축키가 쓰지 않으므로 경고 없음
        XCTAssertTrue(SystemSearchShortcut.otherShortcuts(using: plan.combo, in: hotkeys).isEmpty)

        // 되돌리면 원래 키·켜짐 상태로
        let original = SystemSearchShortcut.unarchive(SystemSearchShortcut.archive(SystemSearchShortcut.entry(in: hotkeys)))
        let restored = SystemSearchShortcut.restoring(plan.hotkeys, original: original)
        XCTAssertTrue(SystemSearchShortcut.systemSearchTakes(optionSpace, in: restored))
        XCTAssertEqual(restored["60"] as? NSDictionary, hotkeys["60"] as? NSDictionary)
    }

    func testTakeoverOnDefaultMacMovesCommandSpace() {
        // 항목이 없는 Mac (시스템 기본 ⌘Space 켜짐)
        let plan = SystemSearchShortcut.takeover([:])
        XCTAssertEqual(plan.combo, SystemSearchShortcut.commandSpace)
        XCTAssertTrue(plan.wasEnabled)
        XCTAssertFalse(SystemSearchShortcut.isEnabled(SystemSearchShortcut.entry(in: plan.hotkeys)))
        // 기본값 ⌥Space 와는 겹치지 않는다
        XCTAssertFalse(SystemSearchShortcut.systemSearchTakes(SearchSettings.defaultHotKey, in: [:]))
        // 이미 꺼 둔 시스템 검색은 겹치지 않는다
        let off: [String: Any] = ["64": ["enabled": false, "value": ["parameters": [32, 49, 524_288], "type": "standard"] as [String: Any]]]
        XCTAssertFalse(SystemSearchShortcut.systemSearchTakes(SearchSettings.defaultHotKey, in: off))
        XCTAssertFalse(SystemSearchShortcut.takeover(off).wasEnabled)
    }

    func testCocoaToCarbonModifiers() {
        XCTAssertEqual(SystemSearchShortcut.carbonModifiers(fromCocoa: 1_048_576), UInt32(cmdKey))
        XCTAssertEqual(SystemSearchShortcut.carbonModifiers(fromCocoa: 1_572_864), UInt32(cmdKey | optionKey))
        XCTAssertEqual(SystemSearchShortcut.carbonModifiers(fromCocoa: 262_144 | 131_072), UInt32(controlKey | shiftKey))
    }

    func testWindowServerFunctionsExist() {
        // 다시 로그인 없이 바로 적용하는 데 쓰는 함수가 이 macOS 에 있는지.
        XCTAssertNotNil(SystemSearchShortcut.liveIsEnabled())
    }
}
