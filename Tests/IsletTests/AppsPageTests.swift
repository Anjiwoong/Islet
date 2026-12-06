import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Launcher
@testable import InputSource
@testable import KeepAwake

/// 설정 창 '앱' 페이지(앱 중심 설정)의 저장·목록 로직.
@MainActor
final class AppsPageTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "IsletTests.Apps.\(UUID().uuidString)"
    private let calc = "/System/Applications/Calculator.app"
    private let korean = "com.apple.inputmethod.Korean.2SetKorean"
    private let combo = KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: UInt32(cmdKey | optionKey))

    override func setUp() async throws { defaults = UserDefaults(suiteName: suite) }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testSameAppPrefersBundleIDThenPath() {
        XCTAssertTrue(AppBundle.sameApp(path: "/A.app", bundleIdentifier: "x", otherPath: "/B.app", otherBundleIdentifier: "x"))
        XCTAssertFalse(AppBundle.sameApp(path: "/A.app", bundleIdentifier: "x", otherPath: "/A.app", otherBundleIdentifier: "y"))
        XCTAssertTrue(AppBundle.sameApp(path: "/Applications/../Applications/A.app", bundleIdentifier: nil, otherPath: "/Applications/A.app", otherBundleIdentifier: "y"))
    }

    func testLauncherSetComboForAppCreatesAndRemovesBinding() {
        let store = LauncherStore(defaults: defaults)
        store.setCombo(combo, forAppPath: calc, bundleIdentifier: "com.apple.calculator", displayName: "계산기")
        XCTAssertEqual(store.bindings.count, 1)
        XCTAssertEqual(store.binding(forAppPath: "/elsewhere/Calc.app", bundleIdentifier: "com.apple.calculator")?.combo, combo)
        // 같은 조합을 다른 앱에 주면 옮겨 간다.
        store.setCombo(combo, forAppPath: "/Applications/Other.app", bundleIdentifier: "com.example.other", displayName: "Other")
        XCTAssertNil(store.binding(forAppPath: calc, bundleIdentifier: "com.apple.calculator")?.combo)
        // 지우면 바인딩도 없어진다.
        store.setCombo(nil, forAppPath: "/Applications/Other.app", bundleIdentifier: "com.example.other", displayName: "Other")
        XCTAssertNil(store.binding(forAppPath: "/Applications/Other.app", bundleIdentifier: "com.example.other"))
        XCTAssertEqual(LauncherStore(defaults: defaults).bindings, store.bindings)
    }

    func testInputSourcePerAppRuleAndEnhancedOverride() {
        let store = InputSourceStore(defaults: defaults)
        store.setInputSource(korean, forAppPath: calc, bundleIdentifier: "com.apple.calculator", displayName: "계산기")
        store.setEnhancedMode(true, forAppPath: calc, bundleIdentifier: "com.apple.calculator", displayName: "계산기")
        XCTAssertEqual(store.rules.count, 1)
        XCTAssertTrue(store.enhancedMode(bundleIdentifier: "com.apple.calculator", appPath: nil))
        XCTAssertFalse(store.enhancedMode(bundleIdentifier: "com.example.none", appPath: nil)) // 전체 기본값(끔)
        store.setInputSource(nil, forAppPath: calc, bundleIdentifier: "com.apple.calculator", displayName: "계산기")
        XCTAssertEqual(store.rules.count, 1, "강화 모드 지정이 남아 있으면 규칙 유지")
        store.setEnhancedMode(nil, forAppPath: calc, bundleIdentifier: "com.apple.calculator", displayName: "계산기")
        XCTAssertTrue(store.rules.isEmpty, "아무것도 지정하지 않으면 규칙 삭제")
    }

    func testOldInputSourceRulesStillDecode() throws {
        // enhancedMode 필드가 없던 예전 저장 형식.
        let old = #"[{"id":"7F1B0C1E-1111-2222-3333-444455556666","appPath":"\#(calc)","bundleIdentifier":"com.apple.calculator","displayName":"계산기","inputSourceID":"\#(korean)"}]"#
        defaults.set(Data(old.utf8), forKey: "inputSource.rules")
        let store = InputSourceStore(defaults: defaults)
        XCTAssertEqual(store.rules.count, 1)
        XCTAssertEqual(store.inputSourceID(bundleIdentifier: "com.apple.calculator", appPath: nil), korean)
        XCTAssertNil(store.rules[0].enhancedMode)
    }

    func testCatalogFilterSearchOnlyConfiguredAndOrder() {
        let apps = [
            InstalledApp(path: "/A/Safari.app", name: "Safari", bundleIdentifier: "com.apple.Safari"),
            InstalledApp(path: "/A/계산기.app", name: "계산기", bundleIdentifier: "com.apple.calculator"),
            InstalledApp(path: "/A/Xcode.app", name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode"),
        ]
        let configured: (InstalledApp) -> Bool = { $0.name == "Xcode" }
        // 이름순은 현재 언어 규칙(localizedStandardCompare)을 따르므로 라틴 이름끼리의 순서만 확인.
        let byName = AppCatalog.filter(apps, query: "", onlyConfigured: false, isConfigured: configured, order: .name).map(\.name)
        XCTAssertEqual(Set(byName), ["Safari", "Xcode", "계산기"])
        XCTAssertLessThan(byName.firstIndex(of: "Safari")!, byName.firstIndex(of: "Xcode")!)
        XCTAssertEqual(AppCatalog.filter(apps, query: "", onlyConfigured: false, isConfigured: configured, order: .configuredFirst).first?.name, "Xcode")
        XCTAssertEqual(AppCatalog.filter(apps, query: "", onlyConfigured: true, isConfigured: configured, order: .name).map(\.name), ["Xcode"])
        XCTAssertEqual(AppCatalog.filter(apps, query: "calcul", onlyConfigured: false, isConfigured: configured, order: .name).map(\.name), ["계산기"])
        XCTAssertEqual(AppCatalog.filter(apps, query: "  saf ", onlyConfigured: false, isConfigured: configured, order: .name).map(\.name), ["Safari"])
    }

    func testCatalogScanFindsSystemApps() {
        let apps = AppCatalog.scan(folders: [.init(url: URL(fileURLWithPath: "/System/Applications"), isSystem: true)])
        XCTAssertTrue(apps.contains { $0.bundleIdentifier == "com.apple.calculator" && $0.isSystem })
        XCTAssertTrue(apps.contains { $0.bundleIdentifier == "com.apple.ActivityMonitor" }, "Utilities 하위 폴더도 훑음")
        XCTAssertEqual(Set(apps.compactMap(\.bundleIdentifier)).count, apps.compactMap(\.bundleIdentifier).count, "번들 ID 중복 없음")
    }

    func testCatalogDefaultScanIncludesFinderAsSystemApp() {
        // Finder 는 앱 폴더가 아닌 /System/Library/CoreServices 에 있어 허용 목록으로 더한다.
        let apps = AppCatalog.scan()
        let finders = apps.filter { $0.bundleIdentifier == "com.apple.finder" }
        XCTAssertEqual(finders.count, 1)
        XCTAssertEqual(finders.first?.path, "/System/Library/CoreServices/Finder.app")
        XCTAssertEqual(finders.first?.isSystem, true, "Finder 는 시스템 앱 — 지울 수 있는 앱으로 나오면 안 됨")
        XCTAssertFalse(apps.contains { $0.path.hasPrefix("/System/Library/CoreServices/") && $0.path.split(separator: "/").count == 4
                                       && $0.bundleIdentifier != "com.apple.finder" },
                       "CoreServices 의 다른 내부 앱은 넣지 않음")
        XCTAssertFalse(apps.contains { $0.bundleIdentifier == "com.apple.dock" })
    }

    func testCatalogExtraSystemAppsAreSystemAndDeduplicated() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("AppCatalogTests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        func makeApp(_ path: String, bid: String) throws -> URL {
            let url = root.appendingPathComponent(path)
            let contents = url.appendingPathComponent("Contents")
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": bid, "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            return url
        }
        _ = try makeApp("User/Mine.app", bid: "test.mine")
        let extra = try makeApp("Core/Extra.app", bid: "test.extra")
        let dupe = try makeApp("Core/Dupe.app", bid: "test.mine")
        let missing = root.appendingPathComponent("Core/Missing.app")
        let notApp = root.appendingPathComponent("Core")

        let apps = AppCatalog.scan(folders: [.init(url: root.appendingPathComponent("User"), isSystem: false)],
                                   extraSystemApps: [extra, dupe, missing, notApp, extra])
        XCTAssertEqual(apps.map(\.bundleIdentifier), ["test.extra", "test.mine"])
        XCTAssertEqual(apps.first { $0.bundleIdentifier == "test.extra" }?.isSystem, true)
        XCTAssertEqual(apps.first { $0.bundleIdentifier == "test.mine" }?.isSystem, false, "같은 번들 ID 는 사용자 폴더 쪽이 남음")
    }

    func testInputShortLabelsAndKoreanEnglishPicks() {
        let items = [
            InputSourceItem(id: "com.apple.keylayout.US", name: "U.S.", isASCIICapable: true),
            InputSourceItem(id: "com.apple.keylayout.ABC", name: "ABC", isASCIICapable: true),
            InputSourceItem(id: korean, name: "2벌식", isASCIICapable: false),
        ]
        XCTAssertEqual(InputSourceCatalog.koreanID(in: items), korean)
        XCTAssertEqual(InputSourceCatalog.englishID(in: items), "com.apple.keylayout.ABC")
        XCTAssertEqual(InputSourceCatalog.shortLabel(id: korean, name: nil), "한")
        XCTAssertEqual(InputSourceCatalog.shortLabel(id: "com.apple.keylayout.ABC", name: "ABC"), "A")
    }

    func testPermissionMonitorMissing() {
        let monitor = PermissionMonitor(check: { $0 == .screenRecording })
        XCTAssertEqual(monitor.missing([.accessibility, .screenRecording, .accessibility]), [.accessibility])
        XCTAssertTrue(monitor.missing([]).isEmpty)
    }

    func testKeepAwakeRemainingFormat() {
        XCTAssertEqual(KeepAwakeController.formatRemaining(5050), "1:24:10")
        XCTAssertEqual(KeepAwakeController.formatRemaining(245), "4:05")
        XCTAssertEqual(KeepAwakeController.formatRemaining(-3), "0:00")
        let now = Date()
        XCTAssertEqual(KeepAwakeController.headline(isActive: true, endDate: now.addingTimeInterval(60), now: now), "켜짐 · 1:00 남음")
        XCTAssertEqual(KeepAwakeController.headline(isActive: true, endDate: nil, now: now), "켜짐 · 무기한")
        XCTAssertEqual(KeepAwakeController.headline(isActive: false, endDate: nil, now: now), "꺼짐")
    }
}

@MainActor
final class QuickToolsTests: XCTestCase {
    func testKeepAwakeToggleUsesLastSelectionAndStatusText() {
        let tools = QuickTools()
        var activated: [TimeInterval?] = []
        var deactivated = 0
        tools.onActivateKeepAwake = { activated.append($0) }
        tools.onDeactivateKeepAwake = { deactivated += 1 }

        tools.toggleKeepAwake()                       // 선택 없음 → 무기한
        XCTAssertEqual(activated.count, 1)
        XCTAssertNil(activated[0] ?? nil)
        tools.activateKeepAwake(tools.keepAwakeDurations[0])
        XCTAssertEqual(activated.last ?? nil, 30 * 60)
        tools.keepAwakeActive = true
        tools.toggleKeepAwake()
        XCTAssertEqual(deactivated, 1)

        let now = Date()
        tools.keepAwakeEndDate = now.addingTimeInterval(90)
        XCTAssertEqual(tools.keepAwakeStatus(at: now), "1:30 남음")
        tools.keepAwakeEndDate = nil
        XCTAssertEqual(tools.keepAwakeStatus(at: now), "무기한")
        XCTAssertEqual(tools.keepAwakeShortRemaining(at: now), "∞")
        tools.keepAwakeActive = false
        XCTAssertEqual(tools.keepAwakeStatus(at: now), "꺼짐")
    }
}

/// 앱 폴더의 심볼릭 링크 (.app) 처리.
final class AppCatalogSymlinkTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("AppCatalogLinks-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    private func makeApp(_ path: String, bid: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        let contents = url.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": bid, "CFBundlePackageType": "APPL"],
                                           format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        return url
    }

    func testLinkToSystemLocationIsSystemApp() throws {
        // /Applications/Safari.app → /System/Cryptexes/... 처럼 /System 아래를 가리키는 링크.
        let target = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        try XCTSkipUnless(fm.fileExists(atPath: target.path))
        let apps = root.appendingPathComponent("Applications")
        try fm.createDirectory(at: apps, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: apps.appendingPathComponent("Calc Link.app"), withDestinationURL: target)

        let found = AppCatalog.scan(folders: [.init(url: apps, isSystem: false)], extraSystemApps: [])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.isSystem, true, "링크를 풀면 /System 아래이므로 시스템 앱")
        XCTAssertEqual(found.first?.isLink, true)
        XCTAssertTrue(found.first.map { AppBundle.isSystemPath($0.resolvedPath) } ?? false)
    }

    func testLinkToUserAppKeepsLinkPathAndRealPath() throws {
        let real = try makeApp("Shared/Games/Real Client.app", bid: "test.client")
        let apps = root.appendingPathComponent("Applications")
        try fm.createDirectory(at: apps, withIntermediateDirectories: true)
        let link = apps.appendingPathComponent("클라이언트.app")
        try fm.createSymbolicLink(at: link, withDestinationURL: real)

        let found = AppCatalog.scan(folders: [.init(url: apps, isSystem: false)], extraSystemApps: [])
        XCTAssertEqual(found.count, 1)
        let app = try XCTUnwrap(found.first)
        XCTAssertEqual(app.path, link.standardizedFileURL.path, "목록·설정에는 앱 폴더의 경로를 쓴다")
        XCTAssertEqual(app.resolvedPath, AppBundle.resolvedURL(real).path)
        XCTAssertTrue(app.isLink)
        XCTAssertFalse(app.isSystem)
        XCTAssertEqual(app.bundleIdentifier, "test.client")
    }

    func testLinkAndTargetInScannedFoldersAppearOnce() throws {
        let real = try makeApp("Applications/Tool.app", bid: "test.tool")
        try fm.createSymbolicLink(at: root.appendingPathComponent("Applications/Tool Alias.app"), withDestinationURL: real)
        // 번들 ID 가 없어도 실제 위치가 같으면 한 번만.
        let plain = root.appendingPathComponent("Applications/NoID.app")
        try fm.createDirectory(at: plain, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root.appendingPathComponent("Applications/NoID Alias.app"), withDestinationURL: plain)

        let found = AppCatalog.scan(folders: [.init(url: root.appendingPathComponent("Applications"), isSystem: false)],
                                    extraSystemApps: [])
        XCTAssertEqual(found.count, 2, found.map(\.path).joined(separator: ", "))
    }

    func testSystemPathRule() {
        XCTAssertTrue(AppBundle.isSystemPath("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"))
        XCTAssertTrue(AppBundle.isSystemPath("/System/Applications/Calculator.app"))
        XCTAssertFalse(AppBundle.isSystemPath("/System/Volumes/Data/Applications/Foo.app"), "데이터 볼륨은 사용자 영역")
        XCTAssertFalse(AppBundle.isSystemPath("/Users/Shared/Games/Client.app"))
        XCTAssertFalse(AppBundle.isSystemPath("/SystemTools/Foo.app"))
    }
}
