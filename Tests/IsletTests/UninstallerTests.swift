import XCTest
@testable import Uninstaller
@testable import IsletCore

final class LeftoverMatchTests: XCTestCase {
    let app = AppIdentity(url: URL(fileURLWithPath: "/Applications/Foo Bar.app"),
                          bundleIdentifier: "com.foo.FooBar", names: ["Foo Bar", "FooBar", "Foo Bar"])

    func testBundleIDMatches() {
        for name in ["com.foo.FooBar", "com.foo.foobar", "com.foo.FooBar.plist", "com.foo.FooBar.savedState",
                     "com.foo.FooBar.binarycookies", "com.foo.FooBar.3A1B2C.plist", "com.foo.FooBar.ABC-123.plist",
                     "ABCDE12345.com.foo.FooBar", "group.com.foo.FooBar"] {
            XCTAssertEqual(LeftoverScanner.match(entry: name, app: app, allowNameMatch: false), .bundleID, name)
        }
    }

    func testPrefixMatchesAreFlaggedAndNotSelectedByDefault() {
        // 같은 회사의 미리보기판·도우미처럼 번들 ID 로 시작하는 다른 이름.
        for name in ["com.foo.FooBar.helper", "com.foo.FooBar.canary", "com.foo.FooBar.canary.plist",
                     "com.foo.FooBar.canary.savedState", "ABCDE12345.com.foo.FooBar.shared", "com.foo.FooBar.updater.plist"] {
            let reason = LeftoverScanner.match(entry: name, app: app, allowNameMatch: true)
            XCTAssertEqual(reason, .bundleIDPrefix, name)
            XCTAssertEqual(reason?.mayBelongToOtherApp, true, name)
        }
        XCTAssertFalse(Leftover(url: URL(fileURLWithPath: "/x/com.foo.FooBar.canary"), reason: .bundleIDPrefix).selectedByDefault)
        XCTAssertTrue(Leftover(url: URL(fileURLWithPath: "/x/com.foo.FooBar"), reason: .bundleID).selectedByDefault)
        XCTAssertTrue(Leftover(url: URL(fileURLWithPath: "/x/Foo Bar"), reason: .name).selectedByDefault)
    }

    func testExecutableNameMatchIsFlagged() {
        // 실행 파일 이름이 여러 앱이 함께 쓰는 런타임 이름인 경우.
        let shared = AppIdentity(url: URL(fileURLWithPath: "/Applications/Editor.app"), bundleIdentifier: "com.example.editor",
                                 names: ["Editor"], executableName: "Runtime")
        XCTAssertEqual(LeftoverScanner.match(entry: "Runtime", app: shared, allowNameMatch: true), .executableName)
        XCTAssertEqual(LeftoverScanner.match(entry: "Editor", app: shared, allowNameMatch: true), .name)
        XCTAssertTrue(Leftover.Reason.executableName.mayBelongToOtherApp)
        // 실행 파일 이름이 앱 이름과 같으면 그냥 이름 일치.
        let same = AppIdentity(url: URL(fileURLWithPath: "/Applications/Foo Bar.app"), bundleIdentifier: "com.foo.FooBar",
                               names: ["FooBar"], executableName: "FooBar")
        XCTAssertNil(same.executableName)
        XCTAssertEqual(LeftoverScanner.match(entry: "FooBar", app: same, allowNameMatch: true), .name)
    }

    func testSimilarButDifferentAppsDoNotMatch() {
        for name in ["com.foo.FooBarPro", "com.foo.FooBarPro.plist", "com.foo", "com.foo.Other.plist",
                     "ABCDE12345.com.foo.FooBarPro", "xcom.foo.FooBar"] {
            XCTAssertNil(LeftoverScanner.match(entry: name, app: app, allowNameMatch: true), name)
        }
    }

    func testNameMatchOnlyWhereAllowedAndExact() {
        XCTAssertEqual(LeftoverScanner.match(entry: "Foo Bar", app: app, allowNameMatch: true), .name)
        XCTAssertEqual(LeftoverScanner.match(entry: "foobar", app: app, allowNameMatch: true), .name)
        XCTAssertEqual(LeftoverScanner.match(entry: "FooBar.log", app: app, allowNameMatch: true), .name)
        XCTAssertNil(LeftoverScanner.match(entry: "Foo Bar", app: app, allowNameMatch: false))
        XCTAssertNil(LeftoverScanner.match(entry: "Foo Bar Helper", app: app, allowNameMatch: true))
        // 너무 짧은 이름은 이름 매칭하지 않는다.
        let short = AppIdentity(url: URL(fileURLWithPath: "/Applications/Go.app"), bundleIdentifier: "io.go.app", names: ["Go"])
        XCTAssertNil(LeftoverScanner.match(entry: "Go", app: short, allowNameMatch: true))
    }

    func testScanFindsLeftoversInFakeLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("IsletUninstall-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let lib = root.appendingPathComponent("Library")
        let expected = [
            "Application Support/Foo Bar/data.db",
            "Application Support/com.foo.FooBar/x",
            "Caches/com.foo.FooBar/cache.bin",
            "Containers/com.foo.FooBar/Data/a",
            "Group Containers/TEAM123.com.foo.FooBar/b",
            "Preferences/com.foo.FooBar.plist",
            "Preferences/ByHost/com.foo.FooBar.ABC-123.plist",
            "Saved Application State/com.foo.FooBar.savedState/windows.plist",
            "LaunchAgents/com.foo.FooBar.updater.plist",
            "HTTPStorages/com.foo.FooBar/c",
            "Logs/FooBar/log.txt",
        ]
        let unrelated = [
            "Application Support/Other/x",
            "Preferences/com.foo.FooBarPro.plist",
            "Containers/com.foo.Other/x",
            "Preferences/Foo Bar.plist", // Preferences 는 이름 매칭 안 함
        ]
        for path in expected + unrelated {
            let url = lib.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }

        let found = LeftoverScanner(libraryURL: lib).scan(app)
        XCTAssertEqual(found.first?.reason, .appBundle)
        let relative = Set(found.dropFirst().map { $0.url.path.replacingOccurrences(of: lib.path + "/", with: "") })
        let expectedTop = Set(expected.map { path -> String in
            // 각 위치 바로 아래 항목(폴더/파일)이 결과 단위다.
            let parts = path.split(separator: "/").map(String.init)
            let depth = path.hasPrefix("Preferences/ByHost") ? 3 : 2
            return parts.prefix(depth).joined(separator: "/")
        })
        XCTAssertEqual(relative, expectedTop)

        let size = LeftoverScanner.diskSize(of: lib.appendingPathComponent("Application Support/Foo Bar"))
        XCTAssertGreaterThan(size, 0)
    }
}

final class UninstallPolicyTests: XCTestCase {
    let isletURL = URL(fileURLWithPath: "/Applications/Islet.app")

    func testRefusals() {
        func refusal(_ path: String, _ bid: String?) -> UninstallPolicy.Refusal? {
            UninstallPolicy.refusal(for: AppIdentity(url: URL(fileURLWithPath: path), bundleIdentifier: bid, names: []),
                                    isletBundleURL: isletURL)
        }
        XCTAssertEqual(refusal("/System/Applications/Calculator.app", "com.apple.calculator"), .systemApp)
        XCTAssertEqual(refusal("/Applications/Safari.app", "com.apple.Safari"), .systemApp)
        XCTAssertEqual(refusal("/Applications/Islet.app", "com.islet.app"), .islet)
        XCTAssertEqual(refusal("/Users/me/Islet copy.app", "com.islet.app"), .islet)
        XCTAssertEqual(refusal("/Applications/Foo", "com.foo"), .notAnApp)
        XCTAssertNil(refusal("/Applications/Slack.app", "com.tinyspeck.slackmacgap"))
    }
}

final class UninstallableAppsTests: XCTestCase {
    let isletURL = URL(fileURLWithPath: "/Applications/Islet.app")

    func listable(_ app: InstalledApp, canTrash: Bool = true) -> Bool {
        UninstallableApps.isListable(app, isletBundleURL: isletURL, canTrash: { _ in canTrash })
    }

    func testSystemAppsAreNeverListed() {
        // 시스템 폴더에서 찾은 앱 — AppCatalog 가 CoreServices 앱을 isSystem 으로 더해도 목록에서 빠져야 한다.
        XCTAssertFalse(listable(InstalledApp(path: "/System/Library/CoreServices/Finder.app", name: "Finder",
                                             bundleIdentifier: "com.apple.finder", isSystem: true)))
        XCTAssertFalse(listable(InstalledApp(path: "/System/Applications/Calculator.app", name: "계산기",
                                             bundleIdentifier: "com.apple.calculator", isSystem: true)))
        // isSystem 만으로도 뺀다 (경로·번들 ID 가 평범해 보여도).
        XCTAssertFalse(listable(InstalledApp(path: "/Applications/Plain.app", name: "Plain",
                                             bundleIdentifier: "com.example.plain", isSystem: true)))
        // isSystem 이 빠져도 /System 아래면 뺀다.
        XCTAssertFalse(listable(InstalledApp(path: "/System/Library/CoreServices/Other.app", name: "Other",
                                             bundleIdentifier: "com.example.other")))
    }

    func testAppleIsletAndUntrashableAppsAreExcluded() {
        XCTAssertFalse(listable(InstalledApp(path: "/Applications/Safari.app", name: "Safari", bundleIdentifier: "com.apple.Safari")))
        XCTAssertFalse(listable(InstalledApp(path: "/Applications/Islet.app", name: "Islet", bundleIdentifier: "com.islet.app")))
        XCTAssertFalse(listable(InstalledApp(path: "/Users/me/Applications/Islet copy.app", name: "Islet", bundleIdentifier: "com.islet.app")))
        let foo = InstalledApp(path: "/Applications/Foo.app", name: "Foo", bundleIdentifier: "com.example.foo")
        XCTAssertTrue(listable(foo))
        XCTAssertFalse(listable(foo, canTrash: false))
    }

    func testCanTrashChecksBundleAndParentPermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("islet-trash-\(UUID().uuidString)")
        let app = dir.appendingPathComponent("Mine.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
            try? FileManager.default.removeItem(at: dir)
        }
        XCTAssertTrue(UninstallableApps.canTrashWithCurrentUser(app))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: app.path)
        XCTAssertFalse(UninstallableApps.canTrashWithCurrentUser(app), "번들에 쓸 수 없으면 옮길 수 없다")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        XCTAssertFalse(UninstallableApps.canTrashWithCurrentUser(app), "들어 있는 폴더에 쓸 수 없으면 옮길 수 없다")
        XCTAssertFalse(UninstallableApps.canTrashWithCurrentUser(URL(fileURLWithPath: "/System/Applications/Calculator.app")))
    }

    func testScannedSystemFolderNeverReachesList() throws {
        // AppCatalog 가 시스템 폴더로 훑은 앱은 (권한 검사와 무관하게) 목록에 오지 않는다.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("islet-catalog-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func makeApp(_ folder: String, _ name: String, _ bid: String, version: String) throws {
            let contents = root.appendingPathComponent("\(folder)/\(name).app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: NSDictionary = ["CFBundleIdentifier": bid, "CFBundleName": name, "CFBundleShortVersionString": version]
            XCTAssertTrue(info.write(to: contents.appendingPathComponent("Info.plist"), atomically: true))
        }
        try makeApp("user", "Editor", "com.example.editor", version: "2.1")
        try makeApp("core", "Viewer", "com.example.viewer", version: "1.0")
        let installed = AppCatalog.scan(folders: [
            .init(url: root.appendingPathComponent("user"), isSystem: false),
            .init(url: root.appendingPathComponent("core"), isSystem: true),
        ], extraSystemApps: [])
        XCTAssertEqual(installed.count, 2)
        let list = UninstallableApps.make(from: installed, isListable: { self.listable($0) })
        XCTAssertEqual(list.map(\.name), ["Editor"])
        XCTAssertEqual(list.first?.version, "2.1")
        XCTAssertNil(list.first?.size)
    }

    func testMakeKeepsSizeOnlyWhenVersionUnchanged() {
        let installed = [InstalledApp(path: "/Applications/A.app", name: "A", bundleIdentifier: "a"),
                         InstalledApp(path: "/Applications/B.app", name: "B", bundleIdentifier: "b")]
        let previous = [UninstallableApp(path: "/Applications/A.app", name: "A", bundleIdentifier: "a", version: "1", size: 10),
                        UninstallableApp(path: "/Applications/B.app", name: "B", bundleIdentifier: "b", version: "1", size: 20)]
        let list = UninstallableApps.make(from: installed, previous: previous,
                                          version: { $0.lastPathComponent == "A.app" ? "1" : "2" }, isListable: { _ in true })
        XCTAssertEqual(list.map(\.size), [10, nil])
        XCTAssertEqual(list.map(\.version), ["1", "2"])
    }

    let sample = [
        UninstallableApp(path: "/Applications/b.app", name: "beta", bundleIdentifier: "com.example.beta", size: 300),
        UninstallableApp(path: "/Applications/A10.app", name: "App 10", bundleIdentifier: "com.example.ten", size: nil),
        UninstallableApp(path: "/Applications/A2.app", name: "App 2", bundleIdentifier: "com.example.two", size: 300),
        UninstallableApp(path: "/Applications/g.app", name: "Gamma", bundleIdentifier: nil, size: 5000),
        UninstallableApp(path: "/Applications/d.app", name: "Delta", bundleIdentifier: "com.example.delta", size: nil),
    ]

    func testSortByName() {
        XCTAssertEqual(UninstallableApps.filter(sample, query: "", order: .name).map(\.name),
                       ["App 2", "App 10", "beta", "Delta", "Gamma"])
    }

    func testSortBySizeLargestFirstUnknownLast() {
        XCTAssertEqual(UninstallableApps.filter(sample, query: "", order: .size).map(\.name),
                       ["Gamma", "App 2", "beta", "App 10", "Delta"])
    }

    func testSearchByNameOrBundleID() {
        XCTAssertEqual(UninstallableApps.filter(sample, query: "  APP ", order: .name).map(\.name), ["App 2", "App 10"])
        XCTAssertEqual(UninstallableApps.filter(sample, query: "example.del", order: .name).map(\.name), ["Delta"])
        XCTAssertEqual(UninstallableApps.filter(sample, query: "gam", order: .size).map(\.name), ["Gamma"])
        XCTAssertTrue(UninstallableApps.filter(sample, query: "없는 앱", order: .name).isEmpty)
    }
}

/// 관리자 권한(root 소유) 앱과 심볼릭 링크 앱.
final class UninstallerLinkAndPermissionTests: XCTestCase {
    let isletURL = URL(fileURLWithPath: "/Applications/Islet.app")
    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("islet-links-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    private func makeApp(_ path: String, bid: String, name: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        let contents = url.appendingPathComponent("Contents")
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: NSDictionary = ["CFBundleIdentifier": bid, "CFBundleName": name, "CFBundlePackageType": "APPL",
                                  "CFBundleShortVersionString": "3.0"]
        XCTAssertTrue(info.write(to: contents.appendingPathComponent("Info.plist"), atomically: true))
        return url
    }

    /// 삭제는 `NSWorkspace.recycle`(사용자 권한)만 쓰고 관리자 권한을 요청하지 않는다.
    /// 그래서 root 소유로 설치된 앱(App Store 앱이 흔히 그렇다)은 목록에 넣지 않는다 — 넣으면 고른 뒤 삭제가 실패한다.
    func testRootOwnedAppsAreNotListedBecauseTrashDoesNotAskForAdmin() {
        let store = InstalledApp(path: "/Applications/Store App.app", name: "Store App", bundleIdentifier: "com.example.store")
        let mine = InstalledApp(path: "/Applications/Mine.app", name: "Mine", bundleIdentifier: "com.example.mine")
        let rootOwned: Set<String> = [store.path]
        let canTrash: (URL) -> Bool = { !rootOwned.contains($0.path) }
        XCTAssertFalse(UninstallableApps.isListable(store, isletBundleURL: isletURL, canTrash: canTrash))
        XCTAssertTrue(UninstallableApps.isListable(mine, isletBundleURL: isletURL, canTrash: canTrash))
    }

    func testListingChecksRealAppAndLink() throws {
        let real = try makeApp("Shared/Client.app", bid: "com.example.client", name: "Client")
        let link = root.appendingPathComponent("Applications/클라이언트.app")
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: real)
        let installed = AppCatalog.scan(folders: [.init(url: link.deletingLastPathComponent(), isSystem: false)], extraSystemApps: [])
        let app = try XCTUnwrap(installed.first)
        XCTAssertEqual(installed.count, 1)

        var checked: [String] = []
        XCTAssertTrue(UninstallableApps.isListable(app, isletBundleURL: isletURL, canTrash: { checked.append($0.path); return true }))
        XCTAssertEqual(Set(checked), [AppBundle.resolvedURL(real).path, link.standardizedFileURL.path], "실제 앱과 링크 모두 옮길 수 있어야")
        // 실제 앱을 옮길 수 없으면 (링크는 지울 수 있어도) 뺀다.
        XCTAssertFalse(UninstallableApps.isListable(app, isletBundleURL: isletURL,
                                                    canTrash: { $0.path != AppBundle.resolvedURL(real).path }))

        let list = UninstallableApps.make(from: installed, isListable: { _ in true })
        XCTAssertEqual(list.first?.path, link.standardizedFileURL.path)
        XCTAssertEqual(list.first?.resolvedPath, AppBundle.resolvedURL(real).path)
        XCTAssertEqual(list.first?.version, "3.0", "버전은 실제 번들에서 읽는다")
        XCTAssertTrue(list.first?.isLink ?? false)
    }

    func testLinkToSystemAppIsNeverListed() throws {
        let target = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        try XCTSkipUnless(fm.fileExists(atPath: target.path))
        let link = root.appendingPathComponent("Fake.app")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        // 번들 ID 가 com.apple 이 아니어도 실제 위치가 /System 이면 거절.
        let app = InstalledApp(path: link.path, name: "Fake", bundleIdentifier: "com.example.fake",
                               resolvedPath: AppBundle.resolvedURL(link).path)
        XCTAssertFalse(UninstallableApps.isListable(app, isletBundleURL: isletURL, canTrash: { _ in true }))
        let identity = try XCTUnwrap(AppIdentity(appURL: link))
        XCTAssertEqual(UninstallPolicy.refusal(for: identity, isletBundleURL: isletURL), .systemApp)
    }

    func testChoosingLinkTargetsRealBundleAndOffersLink() throws {
        let real = try makeApp("Shared/Client.app", bid: "com.example.client", name: "Client")
        let link = root.appendingPathComponent("클라이언트.app")
        try fm.createSymbolicLink(at: link, withDestinationURL: real)

        let identity = try XCTUnwrap(AppIdentity(appURL: link))
        XCTAssertEqual(identity.url.path, AppBundle.resolvedURL(real).path, "지울 대상은 링크가 아니라 실제 앱")
        XCTAssertEqual(identity.linkURL?.path, link.standardizedFileURL.path)
        XCTAssertNil(UninstallPolicy.refusal(for: identity, isletBundleURL: isletURL))

        let library = root.appendingPathComponent("Library")
        try fm.createDirectory(at: library.appendingPathComponent("Preferences"), withIntermediateDirectories: true)
        fm.createFile(atPath: library.appendingPathComponent("Preferences/com.example.client.plist").path, contents: Data())
        let found = LeftoverScanner(libraryURL: library).scan(identity)
        XCTAssertEqual(found.first?.reason, .appBundle)
        XCTAssertEqual(found.first?.url.path, identity.url.path)
        XCTAssertEqual(found.filter { $0.reason == .appLink }.map(\.url.path), [link.standardizedFileURL.path])
        XCTAssertTrue(found.first { $0.reason == .appLink }?.selectedByDefault ?? false, "링크도 함께 지운다")
        XCTAssertGreaterThan(LeftoverScanner.diskSize(of: identity.url), 0, "크기는 실제 번들로 잰다")
    }

    func testPlainAppHasNoLink() throws {
        let app = try makeApp("Plain.app", bid: "com.example.plain", name: "Plain")
        let identity = try XCTUnwrap(AppIdentity(appURL: app))
        XCTAssertNil(identity.linkURL)
        XCTAssertEqual(identity.url, app)
        XCTAssertFalse(LeftoverScanner(libraryURL: root.appendingPathComponent("NoLibrary")).scan(identity).contains { $0.reason == .appLink })
    }
}

/// 앱 삭제 목록이 공용 `AppCatalogMonitor` 를 따라 바뀌는지 (하위 폴더 포함).
@MainActor
final class AppListModelTests: XCTestCase {
    func testListFollowsCatalogMonitorIncludingSubfolders() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("islet-applist-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let folder = AppCatalog.Folder(url: root, isSystem: false)
        let monitor = AppCatalogMonitor(folders: [root], debounce: AppCatalogDebounce(delay: 0.2, maxDelay: 1), latency: 0.05) {
            AppCatalog.scan(folders: [folder], extraSystemApps: [])
        }
        let model = AppListModel(monitor: monitor, isListable: { _ in true })

        func waitFor(_ what: String, _ condition: () -> Bool) async throws {
            for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertTrue(condition(), what)
        }

        model.activate()
        try await waitFor("처음 목록") { !model.isLoading }
        XCTAssertTrue(model.apps.isEmpty)

        // 하위 폴더(예: Utilities)에 설치된 앱도 반영된다.
        let app = root.appendingPathComponent("Utilities/Nested.app/Contents")
        try fm.createDirectory(at: app, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.nested"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Info.plist"))
        try await waitFor("하위 폴더 앱 추가") { model.apps.map(\.bundleIdentifier) == ["test.nested"] }
        try await waitFor("크기 계산") { model.totalSize != nil }

        try fm.removeItem(at: root.appendingPathComponent("Utilities/Nested.app"))
        try await waitFor("앱 삭제") { model.apps.isEmpty }

        model.deactivate()
    }
}
