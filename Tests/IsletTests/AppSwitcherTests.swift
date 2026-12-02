import XCTest
import Carbon.HIToolbox
@testable import AppSwitcher

final class SwitcherItemBuilderTests: XCTestCase {
    let big = CGRect(x: 0, y: 0, width: 800, height: 600)

    func testMergesAXAndCGWindowsInZOrder() {
        let cg = [
            CGWindowRecord(id: 10, pid: 1, bounds: big, isOnScreen: true),             // 앞 창
            CGWindowRecord(id: 11, pid: 1, bounds: CGRect(x: 0, y: 0, width: 20, height: 20), isOnScreen: true), // 너무 작음
            CGWindowRecord(id: 20, pid: 2, bounds: big, isOnScreen: true),
            CGWindowRecord(id: 21, pid: 2, layer: 3, bounds: big, isOnScreen: true),   // 플로팅 레이어
            CGWindowRecord(id: 22, pid: 2, bounds: big, isOnScreen: true),             // AX 에 없는 화면 위 창(팔레트 등)
            CGWindowRecord(id: 12, pid: 1, bounds: big, isOnScreen: false),            // 최소화 (AX 있음)
            CGWindowRecord(id: 30, pid: 3, bounds: big, isOnScreen: false, title: "다른 Space"),
            CGWindowRecord(id: 31, pid: 3, bounds: big, isOnScreen: false),            // Space 없는 숨은 창
            CGWindowRecord(id: 99, pid: 99, bounds: big, isOnScreen: true),            // 일반 앱 아님
        ]
        let ax: [CGWindowID: AXWindowRecord] = [
            10: .init(title: "문서 1", isMinimized: false),
            20: .init(title: "", isMinimized: false),
            12: .init(title: "문서 2", isMinimized: true),
        ]
        let items = SwitcherItemBuilder.build(
            cgWindows: cg, axWindows: ax, regularApps: [1, 2, 3, 4],
            appNames: [1: "에디터", 2: "브라우저", 3: "메모", 4: "창 없는 앱"],
            axTrusted: true, isInUserSpace: { $0 == 30 })

        XCTAssertEqual(items.map(\.windowID), [10, 20, 12, 30, nil])
        XCTAssertEqual(items.map(\.kind), [.visible, .visible, .minimized, .otherSpace, .appOnly])
        XCTAssertEqual(items.map(\.title), ["문서 1", "브라우저", "문서 2", "다른 Space", "창 없는 앱"])
    }

    func testWithoutAccessibilityUsesOnScreenCGWindows() {
        let cg = [CGWindowRecord(id: 1, pid: 1, bounds: big, isOnScreen: true, title: nil)]
        let items = SwitcherItemBuilder.build(cgWindows: cg, axWindows: [:], regularApps: [1], appNames: [1: "앱"],
                                              axTrusted: false, isInUserSpace: { _ in false })
        XCTAssertEqual(items, [SwitcherCandidate(pid: 1, windowID: 1, title: "앱", kind: .visible)])
    }

    func testNonStandardAXWindowsAreSkipped() {
        let cg = [CGWindowRecord(id: 1, pid: 1, bounds: big, isOnScreen: true)]
        let items = SwitcherItemBuilder.build(cgWindows: cg, axWindows: [1: .init(title: "팔레트", isMinimized: false, isStandard: false)],
                                              regularApps: [1], appNames: [1: "앱"], axTrusted: true, isInUserSpace: { _ in false })
        XCTAssertEqual(items.map(\.kind), [.appOnly])
    }
}

final class SwitcherSelectionTests: XCTestCase {
    func testStartsOnPreviousWindowAndWraps() {
        var s = SwitcherSelection(count: 3, columns: 3)
        XCTAssertEqual(s.index, 1)
        s.next(); XCTAssertEqual(s.index, 2)
        s.next(); XCTAssertEqual(s.index, 0)
        s.previous(); XCTAssertEqual(s.index, 2)
        XCTAssertEqual(SwitcherSelection(count: 1, columns: 1).index, 0)
        var empty = SwitcherSelection(count: 0, columns: 1)
        empty.next(); XCTAssertEqual(empty.index, 0)
    }

    func testGridUpDown() {
        var s = SwitcherSelection(count: 7, columns: 3, initial: 1)
        s.down(); XCTAssertEqual(s.index, 4)
        s.down(); XCTAssertEqual(s.index, 4) // 7번째 칸(인덱스 7)은 없음
        s.up(); s.up(); XCTAssertEqual(s.index, 1)
    }

    func testColumnsFitWidth() {
        XCTAssertEqual(SwitcherSelection.columns(count: 20, tileWidth: 220, spacing: 10, availableWidth: 1000), 4)
        XCTAssertEqual(SwitcherSelection.columns(count: 2, tileWidth: 220, spacing: 10, availableWidth: 1000), 2)
        XCTAssertEqual(SwitcherSelection.columns(count: 5, tileWidth: 220, spacing: 10, availableWidth: 100), 1)
    }

    func testPrivateSpaceAPIIsAvailable() {
        // 다른 Space 창 판별에 쓰는 SkyLight 함수가 이 macOS 에 있는지 (없으면 다른 Space 창이 빠진다).
        XCTAssertTrue(SpaceInfo.isAvailable)
    }
}

@MainActor
final class AppSwitcherStoreTests: XCTestCase {
    func testDefaultsAndPersistence() {
        let suite = "IsletTests.Switcher.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AppSwitcherStore(defaults: defaults)
        XCTAssertEqual(store.settings.trigger, .commandTab) // 기본: ⌘Tab
        XCTAssertEqual(store.settings.combo?.displayString, "⌥⇥") // 직접 지정으로 바꿀 때의 기본값
        XCTAssertTrue(store.settings.showThumbnails)

        var changed = 0
        store.onComboChange = { changed += 1 }
        store.settings.showThumbnails = false
        XCTAssertEqual(changed, 0)
        store.settings.trigger = .custom
        store.settings.combo = nil
        XCTAssertEqual(changed, 2)

        let reloaded = AppSwitcherStore(defaults: defaults)
        XCTAssertEqual(reloaded.settings.trigger, .custom)
        XCTAssertNil(reloaded.settings.combo)
        XCTAssertFalse(reloaded.settings.showThumbnails)
    }

    func testOldOptionTabSettingsMigrateToCommandTabOnce() {
        let suite = "IsletTests.SwitcherMigration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        // v1 형식: ⌥Tab, trigger·version 없음
        let v1 = #"{"combo":{"keyCode":48,"carbonModifiers":2048},"showThumbnails":true}"#
        defaults.set(Data(v1.utf8), forKey: "appSwitcher.settings")

        let migrated = AppSwitcherStore(defaults: defaults)
        XCTAssertEqual(migrated.settings.trigger, .commandTab)
        XCTAssertEqual(migrated.settings.version, 2)

        // 이후 사용자가 직접 지정으로 바꾸면 그대로 유지 (다시 마이그레이션하지 않음)
        migrated.settings.trigger = .custom
        XCTAssertEqual(AppSwitcherStore(defaults: defaults).settings.trigger, .custom)
    }
}

final class CommandTabDecisionTests: XCTestCase {
    typealias A = CommandTabTap.Action
    func d(_ type: CGEventType, _ key: Int, _ flags: CGEventFlags, active: Bool) -> A {
        CommandTabTap.decide(type: type, keyCode: key, flags: flags, switcherActive: active)
    }

    func testCommandTabOpensAndCycles() {
        XCTAssertEqual(d(.keyDown, kVK_Tab, .maskCommand, active: false), .begin(reverse: false))
        XCTAssertEqual(d(.keyDown, kVK_Tab, [.maskCommand, .maskShift], active: false), .begin(reverse: true))
        XCTAssertEqual(d(.keyDown, kVK_Tab, .maskCommand, active: true), .next)
        XCTAssertEqual(d(.keyDown, kVK_Tab, [.maskCommand, .maskShift], active: true), .previous)
        XCTAssertEqual(d(.keyUp, kVK_Tab, .maskCommand, active: false), .swallow) // 시스템 전환기에 keyUp 도 안 보냄
    }

    func testNavigationKeysOnlyWhileActive() {
        XCTAssertEqual(d(.keyDown, kVK_ANSI_Grave, .maskCommand, active: true), .previous)
        XCTAssertEqual(d(.keyDown, kVK_LeftArrow, .maskCommand, active: true), .previous)
        XCTAssertEqual(d(.keyDown, kVK_RightArrow, .maskCommand, active: true), .next)
        XCTAssertEqual(d(.keyDown, kVK_UpArrow, .maskCommand, active: true), .up)
        XCTAssertEqual(d(.keyDown, kVK_DownArrow, .maskCommand, active: true), .down)
        XCTAssertEqual(d(.keyDown, kVK_Escape, .maskCommand, active: true), .cancel)
        XCTAssertEqual(d(.keyDown, kVK_Return, .maskCommand, active: true), .commit)
        // 스위처가 닫혀 있으면 ⌘` (같은 앱 창 전환), ⌘← 등은 그대로 앱으로
        XCTAssertEqual(d(.keyDown, kVK_ANSI_Grave, .maskCommand, active: false), .pass)
        XCTAssertEqual(d(.keyDown, kVK_LeftArrow, .maskCommand, active: false), .pass)
        XCTAssertEqual(d(.keyUp, kVK_LeftArrow, .maskCommand, active: false), .pass)
    }

    func testOtherCommandShortcutsPassThrough() {
        for key in [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_C, kVK_ANSI_V, kVK_Space] {
            XCTAssertEqual(d(.keyDown, key, .maskCommand, active: false), .pass)
            XCTAssertEqual(d(.keyDown, key, .maskCommand, active: true), .pass)
        }
        XCTAssertEqual(d(.keyDown, kVK_Tab, [], active: false), .pass)                           // 그냥 Tab
        XCTAssertEqual(d(.keyDown, kVK_Tab, .maskAlternate, active: false), .pass)               // ⌥Tab
        XCTAssertEqual(d(.keyDown, kVK_Tab, [.maskCommand, .maskAlternate], active: false), .pass) // ⌘⌥Tab
        XCTAssertEqual(d(.keyDown, kVK_Tab, [.maskCommand, .maskControl], active: false), .pass)
        XCTAssertEqual(d(.flagsChanged, kVK_Command, .maskCommand, active: true), .pass)
    }
}

final class ThumbnailStoreTests: XCTestCase {
    func img() -> NSImage { NSImage(size: NSSize(width: 10, height: 10)) }

    func testMergeSelectPruneAndStale() {
        var store = ThumbnailStore()
        let t0 = Date(timeIntervalSince1970: 1000)
        store.merge([1: img(), 2: img()], at: t0)
        XCTAssertEqual(Set(store.images(for: [1, 2, 3]).keys), [1, 2])
        // 3 은 없음, 1·2 는 아직 신선
        XCTAssertEqual(store.stale([1, 2, 3], maxAge: 2, now: t0.addingTimeInterval(1)), [3])
        // 오래되면 다시 찍을 대상
        XCTAssertEqual(store.stale([1, 2, 3], maxAge: 2, now: t0.addingTimeInterval(5)), [1, 2, 3])
        store.prune(keeping: [2])
        XCTAssertEqual(Set(store.images.keys), [2])
    }

    func testLimitDropsOldest() {
        var store = ThumbnailStore()
        store.limit = 2
        store.merge([1: img()], at: Date(timeIntervalSince1970: 1))
        store.merge([2: img()], at: Date(timeIntervalSince1970: 2))
        store.merge([3: img()], at: Date(timeIntervalSince1970: 3))
        XCTAssertEqual(Set(store.images.keys), [2, 3])
    }

    func testInitialSelectionIsPreviousApp() {
        // 맨 앞 앱(1)의 창이 두 개 있어도 처음 선택은 다른 앱(2)의 첫 창
        XCTAssertEqual(SwitcherSelection.initialIndex(pids: [1, 1, 2, 3]), 2)
        XCTAssertEqual(SwitcherSelection.initialIndex(pids: [1, 2]), 1)
        XCTAssertEqual(SwitcherSelection.initialIndex(pids: [1, 1]), 1)  // 다른 앱이 없으면 두 번째 창
        XCTAssertEqual(SwitcherSelection.initialIndex(pids: [1]), 0)
        XCTAssertEqual(SwitcherSelection.initialIndex(pids: []), 0)
    }
}
