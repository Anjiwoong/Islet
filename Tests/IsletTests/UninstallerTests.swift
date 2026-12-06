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
        ])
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
